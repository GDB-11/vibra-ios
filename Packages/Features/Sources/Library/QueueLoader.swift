import Domain
import Observation

/// Reúne las canciones de «Reproducir» o «Aleatorio», que pueden estar en varias páginas.
@Observable
@MainActor
public final class QueueLoader {
    public private(set) var isLoading = false
    public private(set) var error: ContentError?

    /// Cambia al cancelar, para descartar lo que llegue de una petición anterior.
    @ObservationIgnored private var generation = 0

    /// `nil` si ya se estaba reuniendo, se canceló, falló o no hay nada que reproducir.
    func resolve(_ fetch: @MainActor () async throws -> [Track]) async -> [Track]? {
        guard !isLoading else { return nil }
        generation += 1
        let current = generation
        isLoading = true
        error = nil
        defer {
            if current == generation { isLoading = false }
        }

        do {
            let tracks = try await fetch()
            guard current == generation, !Task.isCancelled, !tracks.isEmpty else { return nil }
            return tracks
        } catch is CancellationError {
            return nil
        } catch let failure {
            guard current == generation else { return nil }
            error = failure as? ContentError ?? .unexpected
            return nil
        }
    }

    /// Descarta la petición en curso y el aviso.
    public func cancel() {
        generation += 1
        isLoading = false
        error = nil
    }
}
