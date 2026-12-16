import Domain
import Observation

/// Orden de las canciones de una lista. Cada movimiento se guarda al soltar la fila.
@Observable
@MainActor
public final class ReorderPlaylistViewModel: Identifiable {
    public private(set) var state: LoadState<[PlaylistEntry]> = .idle
    public private(set) var loadError: ContentError?
    public private(set) var isSaving = false
    public private(set) var errorMessage: String?

    private let entries: PagedList<PlaylistEntry>
    private let playlistID: String
    private let repository: any LibraryRepository

    init(playlistID: String, repository: any LibraryRepository) {
        self.playlistID = playlistID
        self.repository = repository
        entries = PagedList { try await repository.entries(playlistID: playlistID, cursor: $0) }
    }

    /// Lee todas las páginas: con solo la primera no se podría arrastrar hasta el final.
    public func load() async {
        state = state.reloading
        loadError = nil
        do {
            state = .loaded(try await entries.allItems())
        } catch is CancellationError {
            return
        } catch {
            loadError = error as? ContentError ?? .unexpected
            if state.value == nil { state = .failed }
        }
    }

    /// `destination` llega como en `onMove`: contado antes de sacar la fila de su sitio.
    public func move(from source: Int, to destination: Int) async {
        guard !isSaving, var items = state.value, items.indices.contains(source),
              (0...items.count).contains(destination)
        else { return }
        let position = destination > source ? destination - 1 : destination
        guard position != source else { return }

        let entry = items.remove(at: source)
        items.insert(entry, at: position)
        state = .loaded(items)
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            try await repository.moveEntry(entry.id, inPlaylist: playlistID, to: position)
        } catch {
            errorMessage = String(localized: "No se pudo guardar el orden.")
            // No se sabe si llegó al backend: se muestra lo que haya allí.
            await load()
        }
    }

    public func dismissError() { errorMessage = nil }
}
