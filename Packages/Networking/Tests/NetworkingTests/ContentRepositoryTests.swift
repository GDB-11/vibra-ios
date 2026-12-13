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

private struct StubResponse: Sendable {
    let status: Int
    var body = "{}"
}

/// Responde cada operación con lo configurado y recuerda las rutas pedidas.
private final class ContentTransport: ClientTransport {
    private let responses: [String: StubResponse]
    private let requestedPaths = Mutex<[String]>([])
    private let isOffline: Bool

    init(_ responses: [String: StubResponse] = [:], isOffline: Bool = false) {
        self.responses = responses
        self.isOffline = isOffline
    }

    var paths: [String] { requestedPaths.withLock { $0 } }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        requestedPaths.withLock { $0.append(request.path ?? "") }
        if isOffline { throw URLError(.notConnectedToInternet) }
        let stub = try #require(responses[operationID])
        let contentType = stub.status < 300 ? "application/json" : "application/problem+json"
        let response = HTTPResponse(status: .init(code: stub.status), headerFields: [.contentType: contentType])
        return (response, HTTPBody(stub.body))
    }
}

private func makeConnection(_ transport: ContentTransport, store: SessionStore = SessionStore()) throws -> APIConnection {
    APIConnection(
        baseURL: try #require(URL(string: "https://api.example.invalid")),
        transport: transport,
        store: store
    )
}

private let trackID = "11111111-1111-4111-8111-111111111111"

private let trackPage = """
{
  "items": [{
    "id": "\(trackID)",
    "title": "Pista",
    "album": {
      "id": "22222222-2222-4222-8222-222222222222",
      "title": "Álbum",
      "cover": [
        { "width": 800, "url": "https://images.example.invalid/800.jpg" },
        { "width": 300, "url": "https://images.example.invalid/300.jpg" }
      ]
    },
    "artists": [
      { "id": "33333333-3333-4333-8333-333333333333", "name": "Uno" },
      { "id": "44444444-4444-4444-8444-444444444444", "name": "Dos" }
    ],
    "discNumber": 1,
    "trackNumber": 3,
    "durationMs": 192600,
    "priceCents": 340,
    "currency": "PEN",
    "storeProductId": null,
    "isLocked": true
  }],
  "nextCursor": "siguiente"
}
"""

struct RemoteCatalogRepositoryTests {
    @Test func traduceLaPaginaDePistas() async throws {
        let transport = ContentTransport(["listTracks": StubResponse(status: 200, body: trackPage)])
        let repository = RemoteCatalogRepository(connection: try makeConnection(transport))

        let page = try await repository.tracks(cursor: "anterior")

        let track = try #require(page.items.first)
        #expect(track.id == trackID)
        #expect(track.artistName == "Uno, Dos")
        #expect(track.number == 3)
        #expect(track.durationSeconds == 193)
        #expect(track.price == Money(cents: 340, currencyCode: "PEN"))
        #expect(track.isLocked)
        #expect(track.coverURL?.lastPathComponent == "300.jpg")
        #expect(page.nextCursor == "siguiente")
        let path = try #require(transport.paths.first)
        #expect(path.contains("limit=20"))
        #expect(path.contains("cursor=anterior"))
    }

    @Test func sinRedSeDistingue() async throws {
        let repository = RemoteCatalogRepository(connection: try makeConnection(ContentTransport(isOffline: true)))

        await #expect(throws: ContentError.offline) {
            _ = try await repository.tracks(cursor: nil)
        }
    }
}

private let artistID = "33333333-3333-4333-8333-333333333333"
private let albumID = "22222222-2222-4222-8222-222222222222"

private let artistJSON = #"{ "id": "\#(artistID)", "name": "Uno" }"#

private let albumJSON = """
{
  "id": "\(albumID)",
  "title": "Álbum",
  "artist": \(artistJSON),
  "releaseDate": "2001-12-31",
  "trackCount": 11,
  "priceCents": 1990,
  "currency": "PEN",
  "storeProductId": "album.uno",
  "isLocked": true,
  "cover": null
}
"""

struct RemoteCatalogArtistsAndAlbumsTests {
    private func makeRepository(_ responses: [String: StubResponse]) throws -> (RemoteCatalogRepository, ContentTransport) {
        let transport = ContentTransport(responses)
        return (RemoteCatalogRepository(connection: try makeConnection(transport)), transport)
    }

    @Test func traduceLaPaginaDeArtistas() async throws {
        let (repository, transport) = try makeRepository([
            "listFeaturedArtists": StubResponse(status: 200, body: #"{ "items": [\#(artistJSON)], "nextCursor": "siguiente" }"#)
        ])

        let page = try await repository.featuredArtists(cursor: "anterior")

        let artist = try #require(page.items.first)
        #expect(artist.id == artistID)
        #expect(artist.name == "Uno")
        #expect(page.nextCursor == "siguiente")
        let path = try #require(transport.paths.first)
        #expect(path.contains("limit=20"))
        #expect(path.contains("cursor=anterior"))
    }

    @Test func traduceLaBusquedaAgrupadaPorTipo() async throws {
        let body = """
        {
          "artists": { "items": [\(artistJSON)], "nextCursor": null },
          "albums": { "items": [\(albumJSON)], "nextCursor": "siguiente" },
          "tracks": { "items": [], "nextCursor": null }
        }
        """
        let (repository, transport) = try makeRepository(["search": StubResponse(status: 200, body: body)])

        let results = try await repository.search(query: "uno")

        #expect(results.artists.map(\.id) == [artistID])
        #expect(results.albums.map(\.id) == [albumID])
        #expect(results.albums.first?.isLocked == true)
        #expect(results.tracks.isEmpty)
        let path = try #require(transport.paths.first)
        #expect(path.contains("/v1/search"))
        #expect(path.contains("q=uno"))
        #expect(path.contains("limit=10"))
    }

    @Test func unaBusquedaRechazadaEsUnFallo() async throws {
        let (repository, _) = try makeRepository(["search": StubResponse(status: 400)])

        await #expect(throws: ContentError.unexpected) {
            _ = try await repository.search(query: "uno")
        }
    }

    @Test func traduceLasNovedades() async throws {
        let (repository, transport) = try makeRepository([
            "listNewReleases": StubResponse(status: 200, body: #"{ "items": [\#(albumJSON)], "nextCursor": null }"#)
        ])

        let page = try await repository.newReleases(cursor: nil)

        let album = try #require(page.items.first)
        #expect(album.id == albumID)
        #expect(album.year == 2001)
        #expect(album.isLocked)
        #expect(page.nextCursor == nil)
        let path = try #require(transport.paths.first)
        #expect(path.contains("/v1/albums/new-releases"))
    }

    @Test(arguments: [#""image": null"#, #""image": []"#])
    func unArtistaSinImagenNoLlevaImagenes(image: String) async throws {
        let body = #"{ "id": "\#(artistID)", "name": "Uno", \#(image) }"#
        let (repository, _) = try makeRepository(["getArtist": StubResponse(status: 200, body: body)])

        let artist = try await repository.artist(id: artistID)

        #expect(artist.images.isEmpty)
        #expect(artist.images.url(minWidth: 300) == nil)
    }

    @Test func unArtistaDescartaSoloLaImagenConURLInvalida() async throws {
        let base = "https://cdn.example.com/artists/a0"
        let body = """
        {
          "id": "\(artistID)",
          "name": "Uno",
          "image": [
            { "width": 800, "url": "\(base)/800.jpg" },
            { "width": 300, "url": "" },
            { "width": 600, "url": "\(base)/600.jpg" }
          ]
        }
        """
        let (repository, _) = try makeRepository(["getArtist": StubResponse(status: 200, body: body)])

        let artist = try await repository.artist(id: artistID)

        #expect(artist.images.map(\.width) == [800, 600])
        #expect(artist.images.url(minWidth: 300) == URL(string: "\(base)/600.jpg"))
    }

    @Test(arguments: [("Uno", "U"), ("the strokes", "TS"), ("  Arctic   Monkeys Band ", "AM"), ("", "")])
    func inicialesDelArtista(name: String, initials: String) {
        #expect(Artist(id: artistID, name: name, artworkHue: 0).initials == initials)
    }

    @Test func traduceUnAlbum() async throws {
        let (repository, _) = try makeRepository(["getAlbum": StubResponse(status: 200, body: albumJSON)])

        let album = try await repository.album(id: albumID)

        #expect(album.id == albumID)
        #expect(album.artistID == artistID)
        #expect(album.artistName == "Uno")
        // Un año calculado en la zona del dispositivo daría 2002 en zonas al este de UTC.
        #expect(album.year == 2001)
        #expect(album.trackCount == 11)
        #expect(album.price == Money(cents: 1990, currencyCode: "PEN"))
        #expect(album.storeProductID == "album.uno")
        #expect(album.isLocked)
    }

    @Test func unAlbumSinPortadaNoLlevaImagenes() async throws {
        let (repository, _) = try makeRepository(["getAlbum": StubResponse(status: 200, body: albumJSON)])

        let album = try await repository.album(id: albumID)

        #expect(album.covers.isEmpty)
        #expect(album.covers.url(minWidth: 600) == nil)
    }

    @Test func unAlbumConPortadaConservaSusTamanos() async throws {
        let base = "https://cdn.example.com/covers/c0"
        let withCover = albumJSON.replacingOccurrences(
            of: #""cover": null"#,
            with: """
            "cover": [
              { "width": 800, "url": "\(base)/800.jpg" },
              { "width": 300, "url": "\(base)/300.jpg" },
              { "width": 600, "url": "\(base)/600.jpg" }
            ]
            """
        )
        let (repository, _) = try makeRepository(["getAlbum": StubResponse(status: 200, body: withCover)])

        let album = try await repository.album(id: albumID)

        #expect(album.covers.map(\.width).sorted() == [300, 600, 800])
        #expect(album.covers.url(minWidth: 300)?.absoluteString == "\(base)/300.jpg")
        #expect(album.covers.url(minWidth: 600)?.absoluteString == "\(base)/600.jpg")
        // Si ninguna llega al ancho pedido, se usa la más grande.
        #expect(album.covers.url(minWidth: 1200)?.absoluteString == "\(base)/800.jpg")
    }

    @Test func unAlbumDesbloqueadoNoLlevaCandado() async throws {
        let unlocked = albumJSON.replacingOccurrences(of: #""isLocked": true"#, with: #""isLocked": false"#)
        let (repository, _) = try makeRepository(["getAlbum": StubResponse(status: 200, body: unlocked)])

        let album = try await repository.album(id: albumID)

        #expect(!album.isLocked)
    }

    @Test func pideLosAlbumesDeUnArtista() async throws {
        let (repository, transport) = try makeRepository([
            "listArtistAlbums": StubResponse(status: 200, body: #"{ "items": [\#(albumJSON)], "nextCursor": null }"#)
        ])

        let page = try await repository.albums(artistID: artistID, cursor: nil)

        #expect(page.items.count == 1)
        #expect(page.nextCursor == nil)
        let path = try #require(transport.paths.first)
        #expect(path.contains(artistID))
    }

    @Test func unArtistaInexistenteEsNotFound() async throws {
        let (repository, _) = try makeRepository(["getArtist": StubResponse(status: 404)])

        await #expect(throws: ContentError.notFound) {
            _ = try await repository.artist(id: artistID)
        }
    }

    @Test func unErrorDelServidorEsInesperado() async throws {
        let (repository, _) = try makeRepository(["listNewReleases": StubResponse(status: 500)])

        await #expect(throws: ContentError.unexpected) {
            _ = try await repository.newReleases(cursor: nil)
        }
    }

    @Test func lasPistasDeUnAlbumSeReunenDeTodasLasPaginas() async throws {
        let (repository, transport) = try makeRepository([
            "listAlbumTracks": StubResponse(status: 200, body: trackPage)
        ])

        let tracks = try await repository.tracks(albumID: albumID)

        // El transporte de prueba repite siempre la misma página con `nextCursor`:
        // el tope de páginas corta el bucle.
        #expect(tracks.count == 10)
        #expect(transport.paths.count == 10)
    }

    @Test func sinRedSeDistingueEnElCatalogo() async throws {
        let repository = RemoteCatalogRepository(connection: try makeConnection(ContentTransport(isOffline: true)))

        await #expect(throws: ContentError.offline) {
            _ = try await repository.featuredArtists(cursor: nil)
        }
    }
}

struct RemoteStreamingRepositoryTests {
    private func makeRepository(_ stub: StubResponse) throws -> RemoteStreamingRepository {
        RemoteStreamingRepository(connection: try makeConnection(ContentTransport(["getTrackStream": stub])))
    }

    @Test func un200ConcedeElAcceso() async throws {
        let repository = try makeRepository(StubResponse(
            status: 200,
            body: #"{"url":"https://cdn.example.invalid/pista.flac","expiresAt":"2026-12-04T10:00:00Z"}"#
        ))

        let access = try await repository.streamAccess(trackID: trackID)

        let expected = try #require(URL(string: "https://cdn.example.invalid/pista.flac"))
        #expect(access == .granted(url: expected))
    }

    @Test func un403ConVistaPreviaQuedaBloqueado() async throws {
        let repository = try makeRepository(StubResponse(
            status: 403,
            body: #"{"type":"urn:vibra:problem:playback-locked","previewUrl":"https://cdn.example.invalid/previa.m4a"}"#
        ))

        let access = try await repository.streamAccess(trackID: trackID)

        #expect(access == .locked(previewURL: URL(string: "https://cdn.example.invalid/previa.m4a")))
    }

    @Test func un403SinVistaPreviaQuedaBloqueadoSinURL() async throws {
        let repository = try makeRepository(StubResponse(
            status: 403,
            body: #"{"type":"urn:vibra:problem:playback-locked"}"#
        ))

        let access = try await repository.streamAccess(trackID: trackID)

        #expect(access == .locked(previewURL: nil))
    }

    @Test func un404SeDistingue() async throws {
        let repository = try makeRepository(StubResponse(status: 404))

        await #expect(throws: ContentError.notFound) {
            _ = try await repository.streamAccess(trackID: trackID)
        }
    }

    @Test func unaRenovacionRechazadaTerminaLaSesion() async throws {
        let store = SessionStore()
        let transport = ContentTransport([
            "getTrackStream": StubResponse(status: 401),
            "refreshSession": StubResponse(status: 401)
        ])
        let repository = RemoteStreamingRepository(connection: try makeConnection(transport, store: store))

        await #expect(throws: ContentError.sessionExpired) {
            _ = try await repository.streamAccess(trackID: trackID)
        }
        #expect(try store.load() == nil)
    }
}
