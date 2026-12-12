import AppIntents
import CoreSpotlight
import Domain
import OSLog

/// Publica las canciones en Spotlight y en las frases de Siri.
enum TrackSpotlightIndex {
    // TEMPORAL: diagnóstico de Spotlight sin resultados (VIBR2-1163). Quitar los registros al resolverlo.
    private nonisolated static let logger = Logger(subsystem: "vibra.Vibra", category: "spotlight")

    static func refresh(from repository: any TrackListRepository) async {
        logger.notice("indexar: pidiendo las canciones")
        let tracks: [Track]
        do {
            tracks = try await repository.allTracks()
        } catch {
            // Si el catálogo falla, se conserva lo que ya estaba indexado.
            logger.error("indexar: falló el catálogo: \(String(describing: error), privacy: .public)")
            return
        }
        logger.notice("indexar: \(tracks.count, privacy: .public) canciones del catálogo")
        await replace(with: tracks.map { TrackEntity($0) })
    }

    static func remove() async {
        logger.notice("borrar el índice")
        await replace(with: [])
    }

    // `@concurrent` mantiene el índice, que no es `Sendable`, fuera del actor principal.
    @concurrent
    private static func replace(with entities: [TrackEntity]) async {
        logger.notice("índice disponible: \(CSSearchableIndex.isIndexingAvailable(), privacy: .public)")
        let index = CSSearchableIndex.default()
        // Spotlight es opcional: si falla, la app sigue igual.
        do {
            try await index.deleteAppEntities(ofType: TrackEntity.self)
            logger.notice("borrado correcto")
        } catch {
            logger.error("falló el borrado: \(String(describing: error), privacy: .public)")
        }
        if !entities.isEmpty {
            do {
                try await index.indexAppEntities(entities)
                logger.notice("indexadas \(entities.count, privacy: .public) canciones")
            } catch {
                logger.error("falló el indexado: \(String(describing: error), privacy: .public)")
            }
        }
        VibraShortcuts.updateAppShortcutParameters()
    }
}
