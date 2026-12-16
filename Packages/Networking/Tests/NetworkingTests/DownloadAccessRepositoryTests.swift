import Domain
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import Testing

@testable import Networking

private final class SessionStore: TokenStore {
    private let tokens = Mutex<SessionTokens?>(
        SessionTokens(
            accessToken: "access",
            accessTokenExpiresAt: .now + 900,
            refreshToken: "refresh",
            refreshTokenExpiresAt: .now + 3600
        )
    )

    func load() throws -> SessionTokens? { tokens.withLock { $0 } }
    func save(_ newTokens: SessionTokens) throws { tokens.withLock { $0 = newTokens } }
    func clear() throws { tokens.withLock { $0 = nil } }
}

private struct DownloadTransportStub: ClientTransport {
    var status = 200
    var body = "{}"
    var isOffline = false

    func send(
        _ request: HTTPRequest,
        body requestBody: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        if isOffline { throw URLError(.notConnectedToInternet) }
        #expect(operationID == "getTrackDownload")
        let contentType = status < 300 ? "application/json" : "application/problem+json"
        let response = HTTPResponse(status: .init(code: status), headerFields: [.contentType: contentType])
        return (response, HTTPBody(body))
    }
}

struct RemoteDownloadAccessRepositoryTests {
    private let trackID = "11111111-1111-4111-8111-111111111111"

    private func access(_ transport: DownloadTransportStub) async throws -> DownloadGrant {
        let connection = APIConnection(
            baseURL: try #require(URL(string: "https://api.example.invalid")),
            transport: transport,
            store: SessionStore()
        )
        return try await RemoteDownloadAccessRepository(connection: connection).downloadAccess(trackID: trackID)
    }

    @Test func unaCompraNoCaduca() async throws {
        let body = #"{ "url": "https://cdn.example.invalid/a.flac", "expiresAt": "2030-01-01T00:15:00+00:00", "availableUntil": null }"#

        let grant = try await access(DownloadTransportStub(body: body))

        let url = try #require(URL(string: "https://cdn.example.invalid/a.flac"))
        #expect(grant == .granted(url: url, availableUntil: nil))
    }

    @Test func unaSuscripcionCaducaConElPeriodo() async throws {
        let body = #"{ "url": "https://cdn.example.invalid/a.flac", "expiresAt": "2030-01-01T00:15:00+00:00", "availableUntil": "2030-02-01T00:00:00+00:00" }"#

        let grant = try await access(DownloadTransportStub(body: body))

        let url = try #require(URL(string: "https://cdn.example.invalid/a.flac"))
        let end = try LenientDateTranscoder().decode("2030-02-01T00:00:00+00:00")
        #expect(grant == .granted(url: url, availableUntil: end))
    }

    @Test func un403DeDescargaEstaBloqueado() async throws {
        let body = #"{ "type": "urn:vibra:problem:download-locked", "status": 403 }"#

        #expect(try await access(DownloadTransportStub(status: 403, body: body)) == .locked)
    }

    @Test func otro403NoSeTomaPorBloqueo() async {
        let body = #"{ "type": "urn:vibra:problem:otro", "status": 403 }"#

        await #expect(throws: ContentError.unexpected) {
            _ = try await access(DownloadTransportStub(status: 403, body: body))
        }
    }

    @Test func un404SeDistingue() async {
        await #expect(throws: ContentError.notFound) {
            _ = try await access(DownloadTransportStub(status: 404))
        }
    }

    @Test func sinRedSeDistingue() async {
        await #expect(throws: ContentError.offline) {
            _ = try await access(DownloadTransportStub(isOffline: true))
        }
    }
}
