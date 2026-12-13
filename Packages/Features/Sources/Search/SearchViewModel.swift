import Domain
import Foundation
import Observation

/// Pestaña Buscar: espera antes de consultar y cancela la petición anterior (VIBR2-1196).
@Observable
@MainActor
public final class SearchViewModel {
    /// Longitud que admite el backend, en unidades UTF-16 del texto normalizado.
    private static let queryLength = 2...100

    public var query = ""
    public private(set) var state: LoadState<SearchResults> = .idle
    public private(set) var loadError: ContentError?
    /// Consulta que produjo los resultados visibles.
    public private(set) var searchedQuery = ""

    private let repository: any SearchRepository
    private let entitlements: (any EntitlementsProviding)?
    private let debounce: Duration
    /// Espera y petición en curso. Solo hay una.
    private var request: Task<Void, Never>?
    /// Derechos con los que se pidieron los resultados visibles.
    private var searchedEntitlements: Entitlements?

    public init(
        repository: any SearchRepository,
        entitlements: (any EntitlementsProviding)? = nil,
        debounce: Duration = .milliseconds(350)
    ) {
        self.repository = repository
        self.entitlements = entitlements
        self.debounce = debounce
    }

    /// Derechos actuales: la pantalla vuelve a buscar cuando cambian, porque el backend decide los candados.
    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

    public var loadErrorMessage: String? {
        switch loadError {
        case nil:
            nil
        case .offline:
            String(localized: "No hay conexión con el servidor. Revisa tu red e inténtalo de nuevo.")
        case .sessionExpired:
            String(localized: "Tu sesión ha caducado. Vuelve a entrar.")
        case .tooManyRequests:
            String(localized: "Demasiadas solicitudes. Espera un momento e inténtalo de nuevo.")
        case .notFound, .unexpected:
            String(localized: "No se pudo completar la búsqueda.")
        }
    }

    /// Para cuando cambian el texto o los derechos. No repite una búsqueda que ya se está viendo.
    public func update() async {
        let isNewTerm = term != searchedQuery
        if !isNewTerm, state.value != nil, searchedEntitlements == currentEntitlements {
            request?.cancel()
            return
        }
        await start(after: isNewTerm ? debounce : .zero)
    }

    /// Busca sin esperar: tecla de búsqueda y reintento.
    public func search() async {
        await start(after: .zero)
    }

    /// El texto que se envía, o `nil` si es demasiado corto.
    private var term: String? {
        var term = query.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        while term.utf16.count > Self.queryLength.upperBound {
            term.removeLast()
        }
        return term.utf16.count >= Self.queryLength.lowerBound ? term : nil
    }

    /// Sustituye la petición anterior. Cancelar la tarea que llama cancela también la nueva.
    private func start(after delay: Duration) async {
        request?.cancel()
        guard let term else {
            state = .idle
            loadError = nil
            searchedQuery = ""
            return
        }
        let task = Task { await perform(term, after: delay) }
        request = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func perform(_ term: String, after delay: Duration) async {
        do {
            try await Task.sleep(for: delay)
            loadError = nil
            // Mientras llega la respuesta se conservan los resultados anteriores, si había alguno.
            state = state.value?.isEmpty == false ? state : .loading
            let requested = currentEntitlements
            let results = try await repository.search(query: term)
            // Una petición sustituida no pisa a la nueva, aunque el repositorio no atienda la cancelación.
            guard !Task.isCancelled else { return }
            searchedQuery = term
            searchedEntitlements = requested
            state = .loaded(results)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error as? ContentError ?? .unexpected
            searchedQuery = ""
            state = .failed
        }
    }
}
