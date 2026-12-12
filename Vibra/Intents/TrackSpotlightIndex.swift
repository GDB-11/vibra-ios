import AppIntents
import CoreSpotlight
import Domain

/// Publica las canciones en Spotlight y en las frases de Siri.
enum TrackSpotlightIndex {
    static func refresh(from repository: any TrackListRepository) async {
        // Si el catálogo falla, se conserva lo que ya estaba indexado.
        guard let tracks = try? await repository.allTracks() else { return }
        await replace(with: tracks.map { TrackEntity($0) })
    }

    static func remove() async {
        await replace(with: [])
    }

    // `@concurrent` mantiene el índice, que no es `Sendable`, fuera del actor principal.
    @concurrent
    private static func replace(with entities: [TrackEntity]) async {
        let index = CSSearchableIndex.default()
        // Spotlight es opcional: si falla, la app sigue igual.
        try? await index.deleteAppEntities(ofType: TrackEntity.self)
        if !entities.isEmpty {
            try? await index.indexAppEntities(entities)
        }
        VibraShortcuts.updateAppShortcutParameters()
    }
}
