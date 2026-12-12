import AppIntents
import CoreSpotlight
import Domain

/// Una canción del catálogo, para elegirla en Atajos, nombrarla a Siri o buscarla en Spotlight.
nonisolated struct TrackEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Canción")
    static let defaultQuery = TrackEntityQuery()

    let id: String
    let title: String
    let artistName: String
    let albumTitle: String

    init(_ track: Track) {
        id = track.id
        title = track.title
        artistName = track.artistName
        albumTitle = track.albumTitle
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(artistName) — \(albumTitle)")
    }
}

nonisolated struct TrackEntityQuery: EntityStringQuery {
    @Dependency private var environment: AppEnvironment

    /// Atajos guarda solo el identificador y lo resuelve aquí al ejecutar.
    @MainActor
    func entities(for identifiers: [TrackEntity.ID]) async throws -> [TrackEntity] {
        guard await environment.auth.restoreSession() else { return [] }
        var entities: [TrackEntity] = []
        for id in identifiers {
            do {
                entities.append(TrackEntity(try await environment.tracks.track(id: id)))
            } catch ContentError.notFound {
                continue
            }
        }
        return entities
    }

    /// El backend todavía no tiene búsqueda: se filtra la lista de pistas.
    @MainActor
    func entities(matching string: String) async throws -> [TrackEntity] {
        try await suggestedEntities().filter {
            $0.title.localizedStandardContains(string) || $0.artistName.localizedStandardContains(string)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [TrackEntity] {
        guard await environment.auth.restoreSession() else { return [] }
        return try await environment.tracks.allTracks().map { TrackEntity($0) }
    }
}

extension TrackListRepository {
    /// Reúne las páginas de la lista, con un tope para no pedir sin fin.
    func allTracks(maxPages: Int = 10) async throws -> [Track] {
        var tracks: [Track] = []
        var cursor: String?
        for _ in 0..<maxPages {
            let page = try await self.tracks(cursor: cursor)
            tracks += page.items
            guard let next = page.nextCursor else { break }
            cursor = next
        }
        return tracks
    }
}
