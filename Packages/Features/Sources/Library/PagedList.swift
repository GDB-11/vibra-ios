import Domain
import Observation

/// Lista paginada por cursor. La usan las secciones de Biblioteca y las canciones de una lista.
@Observable
@MainActor
public final class PagedList<Item: Identifiable & Sendable> {
    public private(set) var state: LoadState<[Item]> = .idle
    /// Fallo de la última carga de la primera página. Si ya había elementos, se conservan.
    public private(set) var loadError: ContentError?
    public private(set) var nextPageError: ContentError?
    /// Cursor de la página siguiente; `nil` cuando no hay más.
    public private(set) var nextCursor: String?

    @ObservationIgnored private let fetch: @Sendable (String?) async throws -> Page<Item>
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private var isLoadingNextPage = false
    /// Cambia con cada recarga, para descartar respuestas de una lista anterior.
    @ObservationIgnored private var generation = 0

    init(fetch: @escaping @Sendable (String?) async throws -> Page<Item>) {
        self.fetch = fetch
    }

    /// Pide la primera página.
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
            let page = try await fetch(nil)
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
            let page = try await fetch(cursor)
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
    private static func appending(_ new: [Item], to items: [Item]) -> [Item] {
        var seen = Set(items.map(\.id))
        return items + new.filter { seen.insert($0.id).inserted }
    }
}

extension ContentError {
    /// Mensaje para las pantallas de Biblioteca.
    var libraryMessage: String {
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
