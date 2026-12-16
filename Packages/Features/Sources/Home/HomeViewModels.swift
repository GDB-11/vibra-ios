import Domain
import Foundation
import Observation

/// Inicio: saludo y estantes de novedades, artistas destacados y compras (VIBR2-1186).
/// Cada estante carga y falla por separado.
@Observable
@MainActor
public final class HomeViewModel {
    public struct ShelfState: Sendable {
        public fileprivate(set) var items: [ShelfItem] = []
        /// Hay más elementos de los que caben en el estante.
        public fileprivate(set) var hasMore = false
        /// Fallo de la última carga. Lo que ya se veía se conserva.
        public fileprivate(set) var error: ContentError?
        public fileprivate(set) var isLoading = false
        public fileprivate(set) var hasLoaded = false

        public var errorMessage: String? { error?.catalogMessage }
    }

    static let shelfLimit = 10

    private var shelves: [HomeShelf: ShelfState] = [:]
    private let loader: ShelfLoader
    private let entitlements: (any EntitlementsProviding)?
    /// Cambia con cada recarga de un estante, para descartar respuestas anteriores.
    private var generations: [HomeShelf: Int] = [:]

    public init(
        catalog: any CatalogRepository,
        tracks: any TrackListRepository,
        billing: any BillingRepository,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        loader = ShelfLoader(catalog: catalog, tracks: tracks, billing: billing)
        self.entitlements = entitlements
    }

    /// Derechos actuales: las pantallas recargan cuando cambian, porque el backend decide los candados.
    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

    public func shelf(_ shelf: HomeShelf) -> ShelfState {
        shelves[shelf] ?? ShelfState()
    }

    /// Todos los estantes cargaron y ninguno tiene nada que enseñar.
    public var isEmpty: Bool {
        HomeShelf.allCases.allSatisfy { shelf($0).hasLoaded && shelf($0).items.isEmpty && shelf($0).error == nil }
    }

    /// Volver a la pestaña solo pide lo que todavía no ha cargado.
    public func loadIfNeeded() async {
        await load(HomeShelf.allCases.filter { !shelf($0).hasLoaded })
    }

    /// Recarga todos los estantes.
    public func load() async {
        await load(HomeShelf.allCases)
    }

    /// Carga o reintenta un estante sin tocar los demás.
    public func load(_ shelf: HomeShelf) async {
        let current = (generations[shelf] ?? 0) + 1
        generations[shelf] = current
        update(shelf) {
            $0.error = nil
            $0.isLoading = true
        }

        do {
            let page = try await loader.page(shelf, cursor: nil)
            guard current == generations[shelf] else { return }
            update(shelf) {
                $0.items = Array(page.items.prefix(Self.shelfLimit))
                $0.hasMore = page.items.count > Self.shelfLimit || page.nextCursor != nil
                $0.hasLoaded = true
            }
        } catch is CancellationError {
            // La vista se fue: no es un fallo.
        } catch {
            guard current == generations[shelf] else { return }
            update(shelf) { $0.error = error as? ContentError ?? .unexpected }
        }

        if current == generations[shelf] {
            update(shelf) { $0.isLoading = false }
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

    /// Los estantes se piden a la vez.
    private func load(_ requested: [HomeShelf]) async {
        await withTaskGroup(of: Void.self) { group in
            for shelf in requested {
                group.addTask { await self.load(shelf) }
            }
        }
    }

    private func update(_ shelf: HomeShelf, _ change: (inout ShelfState) -> Void) {
        var state = self.shelf(shelf)
        change(&state)
        shelves[shelf] = state
    }
}

/// «Ver todo» de un estante, paginado por cursor.
@Observable
@MainActor
public final class ShelfViewModel {
    public let shelf: HomeShelf
    public private(set) var state: LoadState<[ShelfItem]> = .idle
    /// Fallo de la última carga de la primera página. Si ya había elementos, se conservan.
    public private(set) var loadError: ContentError?
    public private(set) var nextPageError: ContentError?
    /// Cursor de la página siguiente; `nil` cuando no hay más.
    public private(set) var nextCursor: String?

    private let loader: ShelfLoader
    private let entitlements: (any EntitlementsProviding)?
    private var isLoading = false
    private var isLoadingNextPage = false
    /// Cambia con cada recarga, para descartar respuestas de una lista anterior.
    private var generation = 0

    public init(
        shelf: HomeShelf,
        catalog: any CatalogRepository,
        tracks: any TrackListRepository,
        billing: any BillingRepository,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        self.shelf = shelf
        loader = ShelfLoader(catalog: catalog, tracks: tracks, billing: billing)
        self.entitlements = entitlements
    }

    /// Derechos actuales: las pantallas recargan cuando cambian, porque el backend decide los candados.
    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

    public var loadErrorMessage: String? { loadError?.catalogMessage }

    public var nextPageErrorMessage: String? { nextPageError?.catalogMessage }

    /// Volver a la pantalla no recarga la lista ni pierde la posición.
    public func loadIfNeeded() async {
        guard state.value == nil else { return }
        await load()
    }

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
            let page = try await loader.page(shelf, cursor: nil)
            guard current == generation else { return }
            state = .loaded(Self.appending(page.items, to: []))
            nextCursor = page.nextCursor
            nextPageError = nil
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            loadError = error as? ContentError ?? .unexpected
            if state.value == nil { state = .failed }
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
            let page = try await loader.page(shelf, cursor: cursor)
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

    /// Los elementos repetidos entre páginas romperían la identidad de las filas.
    private static func appending(_ new: [ShelfItem], to items: [ShelfItem]) -> [ShelfItem] {
        var seen = Set(items.map(\.id))
        return items + new.filter { seen.insert($0.id).inserted }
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
    private let entitlements: (any EntitlementsProviding)?
    private let shuffle: @Sendable ([Track]) -> [Track]

    public init(
        albumID: String,
        catalog: any CatalogRepository,
        entitlements: (any EntitlementsProviding)? = nil,
        shuffle: @escaping @Sendable ([Track]) -> [Track] = { $0.shuffled() }
    ) {
        self.albumID = albumID
        self.catalog = catalog
        self.entitlements = entitlements
        self.shuffle = shuffle
    }

    private var playableTracks: [Track] {
        state.value?.tracks.filter { !$0.isLocked } ?? []
    }

    /// Alguna canción está incluida en la suscripción o comprada, sola o con el álbum.
    public var canPlay: Bool { !playableTracks.isEmpty }

    /// Las canciones que el usuario puede oír, en el orden del álbum o en aleatorio.
    public func queue(shuffled: Bool) -> [Track] {
        shuffled ? shuffle(playableTracks) : playableTracks
    }

    /// Derechos actuales: las pantallas recargan cuando cambian, porque el backend decide los candados.
    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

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

    /// Derechos actuales: las pantallas recargan cuando cambian, porque el backend decide los candados.
    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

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
