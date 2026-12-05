import Domain
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import Testing

@testable import Networking

private final class InMemoryTokenStore: TokenStore {
    private let tokens: Mutex<SessionTokens?>

    init(_ tokens: SessionTokens? = nil) {
        self.tokens = Mutex(tokens)
    }

    func load() throws -> SessionTokens? { tokens.withLock { $0 } }
    func save(_ newTokens: SessionTokens) throws { tokens.withLock { $0 = newTokens } }
    func clear() throws { tokens.withLock { $0 = nil } }
}

private final class Counter: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func increment() { count.withLock { $0 += 1 } }
}

private struct OfflineError: Error {}

/// Responde cada operación con un estado fijo y un Problem Details vacío.
private struct StubTransport: ClientTransport {
    let statuses: [String: Int]

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let status = try #require(statuses[operationID])
        let response = HTTPResponse(
            status: .init(code: status),
            headerFields: [.contentType: "application/problem+json"]
        )
        return (response, HTTPBody("{}"))
    }
}

private func makeTokens(_ suffix: String, refreshExpiresIn: TimeInterval = 3600) -> SessionTokens {
    SessionTokens(
        accessToken: "access-\(suffix)",
        accessTokenExpiresAt: .now + 900,
        refreshToken: "refresh-\(suffix)",
        refreshTokenExpiresAt: .now + refreshExpiresIn
    )
}

struct TokenRefresherTests {
    @Test func variasRespuestas401SimultaneasRenuevanUnaSolaVez() async throws {
        let calls = Counter()
        let store = InMemoryTokenStore(makeTokens("1"))
        let refresher = TokenRefresher(store: store) { _ in
            calls.increment()
            try await Task.sleep(for: .milliseconds(50))
            return makeTokens("2")
        }

        let results = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<20 {
                group.addTask { try await refresher.accessToken(replacing: "access-1") }
            }
            return try await group.reduce(into: [String]()) { $0.append($1) }
        }

        #expect(calls.value == 1)
        #expect(results == Array(repeating: "access-2", count: 20))
        #expect(try store.load()?.refreshToken == "refresh-2")
    }

    @Test func un401TardioReutilizaElTokenNuevo() async throws {
        let calls = Counter()
        let refresher = TokenRefresher(store: InMemoryTokenStore(makeTokens("2"))) { _ in
            calls.increment()
            return makeTokens("3")
        }

        let token = try await refresher.accessToken(replacing: "access-1")

        #expect(token == "access-2")
        #expect(calls.value == 0)
    }

    @Test func unaRenovacionRechazadaBorraLaSesionYAvisa() async throws {
        let store = InMemoryTokenStore(makeTokens("1"))
        let refresher = TokenRefresher(store: store) { _ in throw RefreshRejectedError() }
        var expirations = await refresher.expirations().makeAsyncIterator()

        await #expect(throws: AuthError.sessionExpired) {
            try await refresher.accessToken(replacing: "access-1")
        }

        let event: Void? = await expirations.next()
        #expect(event != nil)
        #expect(try store.load() == nil)
    }

    @Test func sinRedSeConservaLaSesionYSePuedeReintentar() async throws {
        let calls = Counter()
        let store = InMemoryTokenStore(makeTokens("1"))
        let refresher = TokenRefresher(store: store) { _ in
            calls.increment()
            if calls.value == 1 { throw OfflineError() }
            return makeTokens("2")
        }

        await #expect(throws: OfflineError.self) {
            try await refresher.accessToken(replacing: "access-1")
        }
        #expect(try store.load()?.refreshToken == "refresh-1")

        let token = try await refresher.accessToken(replacing: "access-1")
        #expect(token == "access-2")
    }

    @Test func cerrarSesionDuranteUnaRenovacionNoRecuperaLosTokens() async throws {
        let started = AsyncStream.makeStream(of: Void.self)
        let release = AsyncStream.makeStream(of: Void.self)
        let store = InMemoryTokenStore(makeTokens("1"))
        let refresher = TokenRefresher(store: store) { _ in
            started.continuation.yield()
            // Espera sin atender la cancelación, como una respuesta que ya viene en camino.
            await Task.detached {
                for await _ in release.stream { break }
            }.value
            return makeTokens("2")
        }

        let pending = Task { try await refresher.accessToken(replacing: "access-1") }
        for await _ in started.stream { break }
        try await refresher.endSession()
        release.continuation.yield()

        await #expect(throws: AuthError.sessionExpired) { try await pending.value }
        #expect(try store.load() == nil)
    }

    @Test func unaSesionConRenovacionCaducadaNoSeRestaura() async throws {
        let store = InMemoryTokenStore(makeTokens("1", refreshExpiresIn: -1))
        let refresher = TokenRefresher(store: store) { _ in makeTokens("2") }

        #expect(await refresher.hasSession() == false)
        #expect(try store.load() == nil)
    }
}

struct AuthMiddlewareTests {
    private let request = HTTPRequest(method: .get, scheme: "https", authority: "example.invalid", path: "/v1/me")

    private func makeMiddleware() -> AuthMiddleware {
        AuthMiddleware(session: TokenRefresher(store: InMemoryTokenStore(makeTokens("1"))) { _ in makeTokens("2") })
    }

    @Test func repiteUnaVezConElTokenNuevo() async throws {
        let baseURL = try #require(URL(string: "https://example.invalid"))
        let calls = Counter()

        let (response, _) = try await makeMiddleware().intercept(
            request, body: nil, baseURL: baseURL, operationID: "getCurrentUser"
        ) { request, _, _ in
            calls.increment()
            let isNew = request.headerFields[.authorization] == "Bearer access-2"
            return (HTTPResponse(status: isNew ? .ok : .unauthorized), nil)
        }

        #expect(response.status.code == 200)
        #expect(calls.value == 2)
    }

    @Test func elInicioDeSesionNoLlevaTokenNiSeRepite() async throws {
        let baseURL = try #require(URL(string: "https://example.invalid"))
        let calls = Counter()

        let (response, _) = try await makeMiddleware().intercept(
            request, body: nil, baseURL: baseURL, operationID: "login"
        ) { request, _, _ in
            calls.increment()
            #expect(request.headerFields[.authorization] == nil)
            return (HTTPResponse(status: .unauthorized), nil)
        }

        #expect(response.status.code == 401)
        #expect(calls.value == 1)
    }
}

struct RemoteAuthRepositoryTests {
    private func makeRepository(
        statuses: [String: Int],
        store: InMemoryTokenStore
    ) throws -> RemoteAuthRepository {
        let baseURL = try #require(URL(string: "https://example.invalid"))
        return RemoteAuthRepository(baseURL: baseURL, transport: StubTransport(statuses: statuses), store: store)
    }

    @Test func elLimiteDeSolicitudesAlEntrarSeDistingue() async throws {
        let repository = try makeRepository(statuses: ["login": 429], store: InMemoryTokenStore())

        await #expect(throws: AuthError.tooManyRequests) {
            try await repository.signIn(email: "ana@example.com", password: "Secreta-1")
        }
    }

    @Test func elLimiteDeSolicitudesAlRegistrarseSeDistingue() async throws {
        let repository = try makeRepository(statuses: ["register": 429], store: InMemoryTokenStore())

        await #expect(throws: AuthError.tooManyRequests) {
            try await repository.register(email: "ana@example.com", password: "Secreta-1", displayName: "Ana")
        }
    }

    @Test func elLimiteDeSolicitudesAlRenovarConservaLaSesion() async throws {
        let store = InMemoryTokenStore(makeTokens("1"))
        let repository = try makeRepository(
            statuses: ["getCurrentUser": 401, "refreshSession": 429],
            store: store
        )

        await #expect(throws: AuthError.tooManyRequests) {
            _ = try await repository.currentUser()
        }
        #expect(try store.load()?.refreshToken == "refresh-1")
    }
}

struct LenientDateTranscoderTests {
    @Test(arguments: [
        "2026-12-02T10:15:30Z",
        "2026-12-02T10:15:30+00:00",
        "2026-12-02T10:15:30.1234567+00:00"
    ])
    func aceptaLasFechasDelBackend(text: String) throws {
        let date = try LenientDateTranscoder().decode(text)

        #expect(Int(date.timeIntervalSince1970) == 1_796_206_530)
    }
}
