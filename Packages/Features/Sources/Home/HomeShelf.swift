import Domain
import Foundation

/// Estantes de Inicio (VIBR2-1186). Cada uno tiene su pantalla «Ver todo».
public enum HomeShelf: Hashable, Sendable, CaseIterable {
    case newReleases
    case featuredArtists
    case purchases

    public var title: String {
        switch self {
        case .newReleases: String(localized: "Novedades")
        case .featuredArtists: String(localized: "Artistas destacados")
        case .purchases: String(localized: "Tus compras")
        }
    }
}

/// Un elemento de un estante. Las compras mezclan álbumes y canciones.
public enum ShelfItem: Identifiable, Hashable, Sendable {
    case album(Album)
    case artist(Artist)
    case track(Track)

    public var id: String {
        switch self {
        case .album(let album): "album-\(album.id)"
        case .artist(let artist): "artist-\(artist.id)"
        case .track(let track): "track-\(track.id)"
        }
    }
}
