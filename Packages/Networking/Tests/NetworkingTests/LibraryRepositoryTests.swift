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

private struct StubTransport: ClientTransport {
    let status: Int
    var body = ""

    func send(
        _ request: HTTPRequest,
        body requestBody: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let contentType = status < 300 ? "application/json" : "application/problem+json"
        let response = HTTPResponse(status: .init(code: status), headerFields: [.contentType: contentType])
        return (response, HTTPBody(body))
    }
}

private func makeRepository(status: Int, body: String = "") throws -> RemoteLibraryRepository {
    RemoteLibraryRepository(
        connection: APIConnection(
            baseURL: try #require(URL(string: "https://api.example.invalid")),
            transport: StubTransport(status: status, body: body),
            store: SessionStore()
        )
    )
}

struct RemoteLibraryRepositoryTests {
    @Test func traduceLaPaginaDeListas() async throws {
        let body = """
        {
          "items": [{ "id": "55555555-5555-4555-8555-555555555555", "name": "Viaje", "trackCount": 4 }],
          "nextCursor": null
        }
        """
        let repository = try makeRepository(status: 200, body: body)

        let page = try await repository.playlists(cursor: nil)

        #expect(page.items.first?.name == "Viaje")
        #expect(page.items.first?.trackCount == 4)
        #expect(page.nextCursor == nil)
    }

    @Test func unaListaLlenaSeDistingue() async throws {
        let repository = try makeRepository(status: 409, body: "{}")

        await #expect(throws: PlaylistFullError.self) {
            try await repository.addTrack(
                "11111111-1111-4111-8111-111111111111",
                toPlaylist: "55555555-5555-4555-8555-555555555555"
            )
        }
    }

    @Test func quitarDeUnaListaAceptaLaRespuestaVacia() async throws {
        let repository = try makeRepository(status: 204)

        try await repository.removeEntry(
            "11111111-1111-4111-8111-111111111111",
            fromPlaylist: "55555555-5555-4555-8555-555555555555"
        )
    }

    @Test func renombrarDevuelveLaListaActualizada() async throws {
        let body = """
        { "id": "55555555-5555-4555-8555-555555555555", "name": "Playa", "trackCount": 4 }
        """
        let repository = try makeRepository(status: 200, body: body)

        let playlist = try await repository.renamePlaylist(id: "55555555-5555-4555-8555-555555555555", to: "Playa")

        #expect(playlist.name == "Playa")
    }

    @Test func borrarUnaListaAceptaLaRespuestaVacia() async throws {
        let repository = try makeRepository(status: 204)

        try await repository.deletePlaylist(id: "55555555-5555-4555-8555-555555555555")
    }

    @Test func moverUnaEntradaAceptaLaRespuestaVacia() async throws {
        let repository = try makeRepository(status: 204)

        try await repository.moveEntry(
            "11111111-1111-4111-8111-111111111111",
            inPlaylist: "55555555-5555-4555-8555-555555555555",
            to: 2
        )
    }

    @Test func marcarMeGustaAceptaLaRespuestaVacia() async throws {
        let repository = try makeRepository(status: 204)

        try await repository.setTrackLiked(true, trackID: "11111111-1111-4111-8111-111111111111")
    }
}
