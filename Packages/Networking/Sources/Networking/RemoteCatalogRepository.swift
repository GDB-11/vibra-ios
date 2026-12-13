import Domain
import Foundation
import OpenAPIRuntime

/// Catálogo contra `vibra-backend`: pistas (VIBR2-1090), artistas y álbumes (VIBR2-1149) y búsqueda (VIBR2-1196).
public struct RemoteCatalogRepository: TrackListRepository, CatalogRepository, SearchRepository {
    private static let pageSize: Int32 = 20
    /// Máximo de resultados por tipo en una búsqueda (el backend admite de 1 a 20).
    private static let searchLimit: Int32 = 10
    /// Tope de páginas al reunir las pistas de un álbum, para no pedir sin fin si el cursor no avanza.
    private static let maxAlbumTrackPages = 10

    private let client: Client
    private let session: TokenRefresher

    public init(connection: APIConnection) {
        client = connection.client
        session = connection.session
    }

    public func tracks(cursor: String?) async throws -> Page<Track> {
        try await mappingContentErrors {
            switch try await client.listTracks(query: .init(limit: Self.pageSize, cursor: cursor)) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { Track($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func track(id: String) async throws -> Track {
        try await mappingContentErrors {
            switch try await client.getTrack(path: .init(id: id)) {
            case .ok(let ok):
                return Track(try ok.body.json)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func featuredArtists(cursor: String?) async throws -> Page<Artist> {
        try await mappingContentErrors {
            switch try await client.listFeaturedArtists(query: .init(limit: Self.pageSize, cursor: cursor)) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { Artist($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func artist(id: String) async throws -> Artist {
        try await mappingContentErrors {
            switch try await client.getArtist(path: .init(id: id)) {
            case .ok(let ok):
                return Artist(try ok.body.json)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func newReleases(cursor: String?) async throws -> Page<Album> {
        try await mappingContentErrors {
            switch try await client.listNewReleases(query: .init(limit: Self.pageSize, cursor: cursor)) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { Album($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func albums(artistID: String, cursor: String?) async throws -> Page<Album> {
        try await mappingContentErrors {
            switch try await client.listArtistAlbums(
                path: .init(id: artistID),
                query: .init(limit: Self.pageSize, cursor: cursor)
            ) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { Album($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func album(id: String) async throws -> Album {
        try await mappingContentErrors {
            switch try await client.getAlbum(path: .init(id: id)) {
            case .ok(let ok):
                return Album(try ok.body.json)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    /// Reúne todas las páginas de pistas del álbum: un álbum cabe en pocas.
    public func tracks(albumID: String) async throws -> [Track] {
        var tracks: [Track] = []
        var cursor: String?
        for _ in 0..<Self.maxAlbumTrackPages {
            let page = try await albumTracksPage(albumID: albumID, cursor: cursor)
            tracks += page.items
            guard let next = page.nextCursor else { return tracks }
            cursor = next
        }
        return tracks
    }

    private func albumTracksPage(albumID: String, cursor: String?) async throws -> Page<Track> {
        try await mappingContentErrors {
            switch try await client.listAlbumTracks(
                path: .init(id: albumID),
                query: .init(limit: Self.pageSize, cursor: cursor)
            ) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { Track($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func search(query: String) async throws -> SearchResults {
        try await mappingContentErrors {
            switch try await client.search(query: .init(q: query, limit: Self.searchLimit)) {
            case .ok(let ok):
                let results = try ok.body.json
                return SearchResults(
                    artists: results.artists.items.map { Artist($0) },
                    albums: results.albums.items.map { Album($0) },
                    tracks: results.tracks.items.map { Track($0) }
                )
            case .unauthorized:
                throw await expireSession()
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    /// Sigue en 401 después de renovar: la cuenta ya no sirve.
    private func expireSession() async -> ContentError {
        await session.expireSession()
        return .sessionExpired
    }
}

private extension Artist {
    init(_ artist: Components.Schemas.ArtistResponse) {
        self.init(
            id: artist.id,
            name: artist.name,
            artworkHue: Track.placeholderHue(for: artist.id),
            images: (artist.image ?? []).compactMap(CoverImage.init)
        )
    }
}

private extension Album {
    /// `isLocked` lo calcula el backend para el usuario con sesión; la app no aplica reglas de acceso.
    init(_ album: Components.Schemas.AlbumResponse) {
        self.init(
            id: album.id,
            title: album.title,
            artistID: album.artist.id,
            artistName: album.artist.name,
            year: Self.year(of: album.releaseDate),
            trackCount: Int(album.trackCount),
            price: Money(cents: Int(album.priceCents), currencyCode: album.currency),
            storeProductID: album.storeProductId,
            isLocked: album.isLocked,
            artworkHue: Track.placeholderHue(for: album.id),
            covers: (album.cover ?? []).compactMap(CoverImage.init)
        )
    }

    /// `releaseDate` llega como `yyyy-MM-dd`; el año se lee del texto para no depender de zonas horarias.
    static func year(of releaseDate: String) -> Int {
        Int(releaseDate.prefix(4)) ?? 0
    }
}

private extension CoverImage {
    /// Descarta una versión cuya URL no sea válida en lugar de fallar todo el álbum o artista.
    init?(_ cover: Components.Schemas.CoverImage) {
        guard let url = URL(string: cover.url) else { return nil }
        self.init(width: Int(cover.width), url: url)
    }
}

private extension Track {
    /// `isLocked` lo calcula el backend para el usuario con sesión; la app no aplica reglas de acceso.
    init(_ track: Components.Schemas.TrackResponse) {
        self.init(
            id: track.id,
            title: track.title,
            albumID: track.album.id,
            albumTitle: track.album.title,
            artistName: track.artists.map(\.name).joined(separator: ", "),
            number: Int(track.trackNumber),
            durationSeconds: (Int(track.durationMs) + 500) / 1000,
            price: Money(cents: Int(track.priceCents), currencyCode: track.currency),
            storeProductID: track.storeProductId,
            isLocked: track.isLocked,
            artworkHue: Self.placeholderHue(for: track.album.id),
            coverURL: Self.coverURL(from: track.album.cover ?? [])
        )
    }

    /// Mismo tono en cada arranque para las pistas de un álbum (`Hasher` cambia entre ejecuciones).
    static func placeholderHue(for albumID: String) -> Int {
        albumID.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 360 }
    }

    /// La portada más pequeña de al menos 300 px o, si no la hay, la más grande.
    static func coverURL(from covers: [Components.Schemas.CoverImage]) -> URL? {
        covers.compactMap(CoverImage.init).url(minWidth: 300)
    }
}
