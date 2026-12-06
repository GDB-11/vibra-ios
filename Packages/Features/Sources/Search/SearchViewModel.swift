import Domain
import Observation

@Observable
@MainActor
public final class SearchViewModel {
    public var query = ""
    public private(set) var state: LoadState<[Track]> = .idle
    /// Consulta que produjo los resultados visibles.
    public private(set) var searchedQuery = ""

    private let repository: any SearchRepository
    private let entitlements: (any EntitlementsProviding)?

    public init(repository: any SearchRepository, entitlements: (any EntitlementsProviding)? = nil) {
        self.repository = repository
        self.entitlements = entitlements
    }

    /// Candado de una pista, con los derechos del usuario si se conocen.
    public func isLocked(_ track: Track) -> Bool {
        entitlements?.isLocked(track) ?? track.isLocked
    }

    public func search() async {
        let submitted = self.query
        state = state.reloading
        do {
            let page = try await repository.searchTracks(query: submitted, cursor: nil)
            searchedQuery = submitted
            state = .loaded(page.items)
        } catch is CancellationError {
            return
        } catch {
            state = .failed
        }
    }
}
