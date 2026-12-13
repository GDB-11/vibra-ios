import Domain
import Observation
import Testing

@testable import SearchFeature

@MainActor
struct SearchViewModelTests {
    @Test(arguments: ["", " ", "a", "  a  "])
    func conMenosDeDosLetrasNoConsulta(query: String) async {
        let repository = StubSearch()
        let viewModel = SearchViewModel(repository: repository, debounce: .zero)
        viewModel.query = query

        await viewModel.update()

        guard case .idle = viewModel.state else {
            Issue.record("Se esperaba el estado inicial")
            return
        }
        #expect(await repository.queries.isEmpty)
    }

    @Test func enviaElTextoSinEspaciosYComoMaximoCienCaracteres() async {
        let repository = StubSearch()
        let viewModel = SearchViewModel(repository: repository, debounce: .zero)

        viewModel.query = "  last  "
        await viewModel.update()
        viewModel.query = String(repeating: "a", count: 130)
        await viewModel.update()

        #expect(await repository.queries == ["last", String(repeating: "a", count: 100)])
    }

    @Test func cancelarDuranteLaEsperaNoConsulta() async {
        let repository = StubSearch()
        let viewModel = SearchViewModel(repository: repository, debounce: .seconds(60))
        viewModel.query = "last"

        let typing = Task { await viewModel.update() }
        typing.cancel()
        await typing.value

        #expect(await repository.queries.isEmpty)
    }

    @Test func unaRespuestaAtrasadaNoPisaALaNueva() async {
        let repository = StubSearch(heldQuery: "vieja")
        let viewModel = SearchViewModel(repository: repository, debounce: .zero)
        viewModel.query = "vieja"
        let old = Task { await viewModel.search() }
        for await _ in repository.held { break }

        viewModel.query = "nueva"
        await viewModel.search()
        // El doble no atiende la cancelación: responde igualmente, después que la nueva.
        await repository.release()
        await old.value

        #expect(viewModel.searchedQuery == "nueva")
        #expect(viewModel.state.value?.artists.map(\.name) == ["nueva"])
    }

    @Test func volverALaPantallaNoRepiteLaBusqueda() async {
        let repository = StubSearch()
        let viewModel = SearchViewModel(repository: repository, debounce: .zero)
        viewModel.query = "last"

        await viewModel.update()
        await viewModel.update()

        #expect(await repository.queries == ["last"])
    }

    @Test func siCambianLosDerechosSeVuelveABuscar() async {
        let repository = StubSearch()
        let entitlements = MutableEntitlements()
        let viewModel = SearchViewModel(repository: repository, entitlements: entitlements, debounce: .zero)
        viewModel.query = "last"
        await viewModel.update()

        entitlements.entitlements = Entitlements(hasActiveSubscription: true)
        await viewModel.update()

        #expect(await repository.queries == ["last", "last"])
    }

    @Test func unFalloSeMuestraYSePuedeReintentar() async {
        let repository = StubSearch()
        await repository.fail(.offline)
        let viewModel = SearchViewModel(repository: repository, debounce: .zero)
        viewModel.query = "last"

        await viewModel.update()

        #expect(viewModel.state.hasFailed)
        #expect(viewModel.loadError == .offline)
        #expect(viewModel.loadErrorMessage != nil)

        await repository.fail(nil)
        await viewModel.search()

        #expect(viewModel.loadError == nil)
        #expect(viewModel.state.value?.artists.count == 1)
    }

    @Test func borrarElTextoVuelveAlEstadoInicial() async {
        let viewModel = SearchViewModel(repository: StubSearch(), debounce: .zero)
        viewModel.query = "last"
        await viewModel.update()

        viewModel.query = ""
        await viewModel.update()

        #expect(viewModel.state.value == nil)
        #expect(!viewModel.state.hasFailed)
        #expect(viewModel.searchedQuery.isEmpty)
    }
}

@Observable
@MainActor
private final class MutableEntitlements: EntitlementsProviding {
    var entitlements: Entitlements? = Entitlements(hasActiveSubscription: false)

    func refresh() async {}
    func clear() { entitlements = nil }
}

/// Devuelve un artista con el nombre de la consulta. Puede retener una consulta o fallar.
private actor StubSearch: SearchRepository {
    private(set) var queries: [String] = []
    /// Avisa cuando la consulta retenida ya está esperando.
    nonisolated let held: AsyncStream<Void>
    private let heldSignal: AsyncStream<Void>.Continuation
    private let heldQuery: String?
    private var continuation: CheckedContinuation<Void, Never>?
    private var failure: ContentError?

    init(heldQuery: String? = nil) {
        self.heldQuery = heldQuery
        (held, heldSignal) = AsyncStream.makeStream(of: Void.self)
    }

    func fail(_ error: ContentError?) {
        failure = error
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }

    func search(query: String) async throws -> SearchResults {
        queries.append(query)
        if query == heldQuery {
            await withCheckedContinuation {
                continuation = $0
                heldSignal.yield()
            }
        }
        if let failure { throw failure }
        return SearchResults(artists: [Artist(id: query, name: query, artworkHue: 0)])
    }
}
