import Domain
import Foundation
import Observation

/// Inicio: la lista de pistas del backend, paginada por cursor (VIBR2-1091).
@Observable
@MainActor
public final class HomeViewModel {
    public private(set) var state: LoadState<[Track]> = .idle
    /// Fallo de la última carga de la primera página. Si ya había canciones, se conservan.
    public private(set) var loadError: ContentError?
    public private(set) var nextPageError: ContentError?
    /// Cursor de la página siguiente; `nil` cuando no hay más.
    public private(set) var nextCursor: String?

    private let repository: any TrackListRepository
    private let entitlements: (any EntitlementsProviding)?
    private var isLoading = false
    private var isLoadingNextPage = false
    /// Cambia con cada recarga, para descartar respuestas de una lista anterior.
    private var generation = 0

    public init(repository: any TrackListRepository, entitlements: (any EntitlementsProviding)? = nil) {
        self.repository = repository
        self.entitlements = entitlements
    }

    /// Candado de una pista, con los derechos del usuario si se conocen.
    public func isLocked(_ track: Track) -> Bool {
        entitlements?.isLocked(track) ?? track.isLocked
    }

    public var loadErrorMessage: String? {
        loadError.map { Self.message(for: $0) }
    }

    public var nextPageErrorMessage: String? {
        nextPageError.map { Self.message(for: $0) }
    }

    /// Volver a la pestaña no recarga la lista ni pierde la posición.
    public func loadIfNeeded() async {
        guard state.value == nil else { return }
        await load()
    }

    /// Pide la primera página y sustituye la lista.
    public func load() async {
        generation += 1
        let current = generation
        isLoading = true
        isLoadingNextPage = false
        loadError = nil
        state = state.reloading
        defer {
            if current == generation { isLoading = false }
        }

        do {
            let page = try await repository.tracks(cursor: nil)
            guard current == generation else { return }
            state = .loaded(Self.appending(page.items, to: []))
            nextCursor = page.nextCursor
            nextPageError = nil
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            loadError = error as? ContentError ?? .unexpected
            if state.value == nil {
                state = .failed
            }
        }
    }

    /// Añade la página siguiente. Solo hay una petición a la vez.
    public func loadNextPage() async {
        guard let cursor = nextCursor, state.value != nil, !isLoading, !isLoadingNextPage else { return }
        let current = generation
        isLoadingNextPage = true
        nextPageError = nil
        defer {
            if current == generation { isLoadingNextPage = false }
        }

        do {
            let page = try await repository.tracks(cursor: cursor)
            guard current == generation else { return }
            state = .loaded(Self.appending(page.items, to: state.value ?? []))
            nextCursor = page.nextCursor
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            nextPageError = error as? ContentError ?? .unexpected
        }
    }

    /// Saludo según la hora del dispositivo.
    public func greeting(at date: Date = .now, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: String(localized: "Buenos días")
        case 12..<20: String(localized: "Buenas tardes")
        default: String(localized: "Buenas noches")
        }
    }

    /// Las pistas repetidas entre páginas romperían la identidad de las filas.
    private static func appending(_ new: [Track], to tracks: [Track]) -> [Track] {
        var seen = Set(tracks.map(\.id))
        return tracks + new.filter { seen.insert($0.id).inserted }
    }

    private static func message(for error: ContentError) -> String {
        switch error {
        case .offline:
            String(localized: "No hay conexión con el servidor. Revisa tu red e inténtalo de nuevo.")
        case .sessionExpired:
            String(localized: "Tu sesión ha caducado. Vuelve a entrar.")
        case .tooManyRequests:
            String(localized: "Demasiadas solicitudes. Espera un momento e inténtalo de nuevo.")
        case .notFound, .unexpected:
            String(localized: "No se pudieron cargar las canciones.")
        }
    }
}

public struct AlbumDetailContent: Sendable {
    public let album: Album
    public let tracks: [Track]
}

@Observable
@MainActor
public final class AlbumDetailViewModel {
    public private(set) var state: LoadState<AlbumDetailContent> = .idle

    private let albumID: String
    private let catalog: any CatalogRepository
    private let library: any LibraryRepository
    private let entitlements: (any EntitlementsProviding)?

    public init(
        albumID: String,
        catalog: any CatalogRepository,
        library: any LibraryRepository,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        self.albumID = albumID
        self.catalog = catalog
        self.library = library
        self.entitlements = entitlements
    }

    /// Candado de una pista, con los derechos del usuario si se conocen.
    public func isLocked(_ track: Track) -> Bool {
        entitlements?.isLocked(track) ?? track.isLocked
    }

    /// Candado de un álbum, con los derechos del usuario si se conocen.
    public func isLocked(_ album: Album) -> Bool {
        entitlements?.isLocked(album) ?? album.isLocked
    }

    public func load() async {
        state = state.reloading
        do {
            let album = try await catalog.album(id: albumID)
            let tracks = try await catalog.tracks(albumID: albumID)
            state = .loaded(AlbumDetailContent(album: album, tracks: tracks))
        } catch is CancellationError {
            return
        } catch {
            state = .failed
        }
    }

    /// El estado del corazón llegará del backend; por ahora solo se envía la intención.
    public func likeAlbum() async {
        // Con datos de ejemplo no cambia nada. Falta mostrar el error cuando exista el backend.
        try? await library.setAlbumLiked(true, albumID: albumID)
    }
}

public struct ArtistContent: Sendable {
    public let artist: Artist
    public let albums: [Album]
}

@Observable
@MainActor
public final class ArtistViewModel {
    public private(set) var state: LoadState<ArtistContent> = .idle

    private let artistID: String
    private let catalog: any CatalogRepository
    private let entitlements: (any EntitlementsProviding)?

    public init(artistID: String, catalog: any CatalogRepository, entitlements: (any EntitlementsProviding)? = nil) {
        self.artistID = artistID
        self.catalog = catalog
        self.entitlements = entitlements
    }

    /// Candado de un álbum, con los derechos del usuario si se conocen.
    public func isLocked(_ album: Album) -> Bool {
        entitlements?.isLocked(album) ?? album.isLocked
    }

    public func load() async {
        state = state.reloading
        do {
            let artist = try await catalog.artist(id: artistID)
            let albums = try await catalog.albums(artistID: artistID, cursor: nil)
            state = .loaded(ArtistContent(artist: artist, albums: albums.items))
        } catch is CancellationError {
            return
        } catch {
            state = .failed
        }
    }
}
