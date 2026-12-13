import Foundation
import Observation

/// Qué canciones tienen «Me gusta». Lo comparten el reproductor y todas las listas,
/// porque el catálogo no lo indica en cada pista.
@Observable
@MainActor
public final class LikesStore {
    /// Tope de páginas, para no pedir sin fin si el cursor no avanza.
    private static let maxPages = 100

    public private(set) var likedIDs: Set<String> = []
    /// Fallo del último cambio, para avisar al usuario.
    public private(set) var errorMessage: String?
    /// Sube con cada cambio que confirma el backend.
    public private(set) var changeCount = 0

    @ObservationIgnored private let repository: any LibraryRepository
    /// Cambios enviados y todavía sin respuesta.
    @ObservationIgnored private var pending: [String: Bool] = [:]
    /// Cambios hechos desde que empezó la última lectura, que su respuesta puede no incluir.
    @ObservationIgnored private var recent: [String: Bool] = [:]
    /// Cambia al cerrar sesión, para descartar respuestas de la cuenta anterior.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var refreshCount = 0

    public init(repository: any LibraryRepository) {
        self.repository = repository
    }

    public func isLiked(_ trackID: String) -> Bool {
        likedIDs.contains(trackID)
    }

    /// Lee todos los me gusta. Si falla, se conserva lo que ya se sabía.
    public func refresh() async {
        refreshCount += 1
        let current = refreshCount
        let startedSession = session
        recent = pending

        var found: Set<String> = []
        var cursor: String?
        do {
            for _ in 0..<Self.maxPages {
                let page = try await repository.likedTracks(cursor: cursor)
                found.formUnion(page.items.map(\.id))
                guard let next = page.nextCursor else { break }
                cursor = next
            }
        } catch {
            return
        }
        guard current == refreshCount, startedSession == session else { return }
        for (trackID, isLiked) in recent {
            if isLiked { found.insert(trackID) } else { found.remove(trackID) }
        }
        likedIDs = found
    }

    /// Añade canciones que otra pantalla ha leído de la lista de me gusta.
    public func noteLiked(_ trackIDs: [String]) {
        likedIDs.formUnion(trackIDs.filter { pending[$0] == nil })
    }

    /// Cambia el corazón al momento y lo deshace si el backend no lo acepta.
    public func toggle(_ trackID: String) async {
        guard pending[trackID] == nil else { return }
        let isLiked = !likedIDs.contains(trackID)
        let startedSession = session
        pending[trackID] = isLiked
        errorMessage = nil
        apply(isLiked, to: trackID)

        do {
            try await repository.setTrackLiked(isLiked, trackID: trackID)
            guard startedSession == session else { return }
            changeCount += 1
        } catch {
            guard startedSession == session else { return }
            apply(!isLiked, to: trackID)
            errorMessage = isLiked
                ? String(localized: "No se pudo añadir a Me gusta.")
                : String(localized: "No se pudo quitar de Me gusta.")
        }
        pending[trackID] = nil
    }

    public func dismissError() {
        errorMessage = nil
    }

    public func clear() {
        session += 1
        likedIDs = []
        pending = [:]
        recent = [:]
        errorMessage = nil
    }

    private func apply(_ isLiked: Bool, to trackID: String) {
        recent[trackID] = isLiked
        if isLiked { likedIDs.insert(trackID) } else { likedIDs.remove(trackID) }
    }
}
