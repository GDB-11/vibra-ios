import Domain
import Foundation
import Observation

/// Inicio: álbumes y artistas (VIBR2-1150) y la lista de pistas del backend, paginada por cursor (VIBR2-1091).
@Observable
@MainActor
public final class HomeViewModel {
    public private(set) var state: LoadState<[Track]> = .idle
    /// Fallo de la última carga de la primera página. Si ya había canciones, se conservan.
    public private(set) var loadError: ContentError?
    public private(set) var nextPageError: ContentError?
    /// Cursor de la página siguiente; `nil` cuando no hay más.
    public private(set) var nextCursor: String?
    /// Primera página de álbumes y de artistas. Vacíos hasta que carguen o si fallan.
    public private(set) var albums: [Album] = []
    public private(set) var artists: [Artist] = []
    /// Fallo de la última carga de los estantes; no afecta a la lista de pistas.
    public private(set) var shelvesError: ContentError?

    private let repository: any TrackListRepository
    private let catalog: (any CatalogRepository)?
    private let entitlements: (any EntitlementsProviding)?
    private var isLoading = false
    private var isLoadingNextPage = false
    /// Cambia con cada recarga, para descartar respuestas de una lista anterior.
    private var generation = 0

    public init(
        repository: any TrackListRepository,
        catalog: (any CatalogRepository)? = nil,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        self.repository = repository
        self.catalog = catalog
        self.entitlements = entitlements
    }

    /// Candado de un álbum, con los derechos del usuario si se conocen.
    public func isLocked(_ album: Album) -> Bool {
        entitlements?.isLocked(album) ?? album.isLocked
    }

    public var shelvesErrorMessage: String? {
        shelvesError?.catalogMessage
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

    /// Pide los estantes y la primera página de pistas, y sustituye lo que había.
    public func load() async {
        async let shelves: Void = loadShelves()
        await loadTracks()
        await shelves
    }

    /// Álbumes y artistas se piden a la vez. Si uno falla se conserva lo que ya se veía.
    private func loadShelves() async {
        guard let catalog else { return }
        shelvesError = nil
        do {
            async let albumPage = catalog.albums(cursor: nil)
            async let artistPage = catalog.artists(cursor: nil)
            let (newAlbums, newArtists) = try await (albumPage, artistPage)
            albums = newAlbums.items
            artists = newArtists.items
        } catch is CancellationError {
            return
        } catch {
            shelvesError = error as? ContentError ?? .unexpected
        }
    }

    private func loadTracks() async {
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
    public private(set) var loadError: ContentError?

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

    public var loadErrorMessage: String? { loadError?.catalogMessage }

    public func load() async {
        state = state.reloading
        loadError = nil
        do {
            async let album = catalog.album(id: albumID)
            async let tracks = catalog.tracks(albumID: albumID)
            state = .loaded(AlbumDetailContent(album: try await album, tracks: try await tracks))
        } catch is CancellationError {
            return
        } catch {
            loadError = error as? ContentError ?? .unexpected
            if state.value == nil { state = .failed }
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
    public private(set) var loadError: ContentError?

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

    public var loadErrorMessage: String? { loadError?.catalogMessage }

    public func load() async {
        state = state.reloading
        loadError = nil
        do {
            async let artist = catalog.artist(id: artistID)
            async let albums = catalog.albums(artistID: artistID, cursor: nil)
            state = .loaded(ArtistContent(artist: try await artist, albums: try await albums.items))
        } catch is CancellationError {
            return
        } catch {
            loadError = error as? ContentError ?? .unexpected
            if state.value == nil { state = .failed }
        }
    }
}

extension ContentError {
    /// Mensaje para las pantallas de catálogo (Inicio, artista y álbum).
    var catalogMessage: String {
        switch self {
        case .offline:
            String(localized: "No hay conexión con el servidor. Revisa tu red e inténtalo de nuevo.")
        case .sessionExpired:
            String(localized: "Tu sesión ha caducado. Vuelve a entrar.")
        case .tooManyRequests:
            String(localized: "Demasiadas solicitudes. Espera un momento e inténtalo de nuevo.")
        case .notFound:
            String(localized: "Este contenido ya no está disponible.")
        case .unexpected:
            String(localized: "No se pudo cargar el contenido.")
        }
    }
}
