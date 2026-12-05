import Domain
import Foundation

/// Catálogo contra `vibra-backend`. Por ahora solo la lista de pistas (VIBR2-1090).
public struct RemoteCatalogRepository: TrackListRepository {
    private static let pageSize: Int32 = 20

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
                // Sigue en 401 después de renovar: la cuenta ya no sirve.
                await session.expireSession()
                throw ContentError.sessionExpired
            case .notModified, .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }
}

private extension Track {
    /// La lista no dice qué está bloqueado: `isLocked` queda en `false` y el backend
    /// decide al pedir la reproducción.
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
            isLocked: false,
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
        let sorted = covers.sorted { $0.width < $1.width }
        guard let cover = sorted.first(where: { $0.width >= 300 }) ?? sorted.last else { return nil }
        return URL(string: cover.url)
    }
}
