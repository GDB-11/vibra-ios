import Domain
import Foundation
import OpenAPIRuntime

/// Listas, me gusta e historial contra `vibra-backend` (VIBR2-1217).
public struct RemoteLibraryRepository: LibraryRepository {
    private static let pageSize: Int32 = 20
    /// Máximo del backend: los me gusta se leen enteros para pintar los corazones.
    private static let likesPageSize: Int32 = 50
    /// Un día, el máximo que admite el backend.
    private static let maxPlayedMs = 86_400_000

    private let client: Client
    private let session: TokenRefresher

    public init(connection: APIConnection) {
        client = connection.client
        session = connection.session
    }

    public func playlists(cursor: String?) async throws -> Page<Playlist> {
        try await mappingContentErrors {
            switch try await client.listPlaylists(query: .init(limit: Self.pageSize, cursor: cursor)) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { Playlist($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func playlist(id: String) async throws -> Playlist {
        try await mappingContentErrors {
            switch try await client.getPlaylist(path: .init(id: id)) {
            case .ok(let ok):
                return Playlist(try ok.body.json)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func createPlaylist(name: String) async throws -> Playlist {
        try await mappingContentErrors {
            switch try await client.createPlaylist(body: .json(.init(name: name))) {
            case .created(let created):
                return Playlist(try created.body.json)
            case .unauthorized:
                throw await expireSession()
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func entries(playlistID: String, cursor: String?) async throws -> Page<PlaylistEntry> {
        try await mappingContentErrors {
            switch try await client.listPlaylistTracks(
                path: .init(id: playlistID),
                query: .init(limit: Self.pageSize, cursor: cursor)
            ) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { PlaylistEntry($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func addTrack(_ trackID: String, toPlaylist playlistID: String) async throws {
        try await mappingContentErrors { () async throws -> Void in
            switch try await client.addPlaylistTrack(path: .init(id: playlistID), body: .json(.init(trackId: trackID))) {
            case .created:
                return
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .conflict:
                throw PlaylistFullError()
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func removeEntry(_ entryID: String, fromPlaylist playlistID: String) async throws {
        try await mappingContentErrors { () async throws -> Void in
            switch try await client.removePlaylistTrack(path: .init(id: playlistID, entryId: entryID)) {
            case .noContent:
                return
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func renamePlaylist(id: String, to name: String) async throws -> Playlist {
        try await mappingContentErrors {
            switch try await client.renamePlaylist(path: .init(id: id), body: .json(.init(name: name))) {
            case .ok(let ok):
                return Playlist(try ok.body.json)
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func deletePlaylist(id: String) async throws {
        try await mappingContentErrors { () async throws -> Void in
            switch try await client.deletePlaylist(path: .init(id: id)) {
            case .noContent:
                return
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func moveEntry(_ entryID: String, inPlaylist playlistID: String, to position: Int) async throws {
        try await mappingContentErrors { () async throws -> Void in
            switch try await client.movePlaylistTrack(
                path: .init(id: playlistID, entryId: entryID),
                body: .json(.init(position: Int32(position)))
            ) {
            case .noContent:
                return
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func likedTracks(cursor: String?) async throws -> Page<Track> {
        try await mappingContentErrors {
            switch try await client.listLikedTracks(query: .init(limit: Self.likesPageSize, cursor: cursor)) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { Track($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    public func setTrackLiked(_ isLiked: Bool, trackID: String) async throws {
        if isLiked {
            try await like(trackID)
        } else {
            try await unlike(trackID)
        }
    }

    public func history(cursor: String?) async throws -> Page<PlayEvent> {
        try await mappingContentErrors {
            switch try await client.listPlayHistory(query: .init(limit: Self.pageSize, cursor: cursor)) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { PlayEvent($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expireSession()
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    /// Un `401` aquí no cierra la sesión: la última reproducción puede enviarse justo después de salir,
    /// y cualquier otra solicitud detectará una sesión caducada.
    public func recordPlay(trackID: String, playedMs: Int) async throws {
        let playedMs = Int32(min(max(playedMs, 0), Self.maxPlayedMs))
        try await mappingContentErrors { () async throws -> Void in
            switch try await client.recordPlay(body: .json(.init(trackId: trackID, playedMs: playedMs))) {
            case .noContent:
                return
            case .unauthorized:
                throw ContentError.sessionExpired
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    private func like(_ trackID: String) async throws {
        try await mappingContentErrors { () async throws -> Void in
            switch try await client.likeTrack(path: .init(trackId: trackID)) {
            case .noContent:
                return
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    private func unlike(_ trackID: String) async throws {
        try await mappingContentErrors { () async throws -> Void in
            switch try await client.unlikeTrack(path: .init(trackId: trackID)) {
            case .noContent:
                return
            case .unauthorized:
                throw await expireSession()
            case .notFound:
                throw ContentError.notFound
            case .badRequest, .internalServerError, .undocumented:
                throw ContentError.unexpected
            }
        }
    }

    /// Sigue en 401 después de renovar: la cuenta ya no sirve.
    private func expireSession() async -> ContentError {
        await session.expireSession()
        return .sessionExpired
    }
}

private extension Playlist {
    init(_ playlist: Components.Schemas.PlaylistResponse) {
        self.init(
            id: playlist.id,
            name: playlist.name,
            trackCount: Int(playlist.trackCount),
            artworkHue: Track.placeholderHue(for: playlist.id)
        )
    }
}

private extension PlaylistEntry {
    init(_ entry: Components.Schemas.PlaylistEntryResponse) {
        self.init(id: entry.id, track: Track(entry.track))
    }
}

private extension PlayEvent {
    init(_ event: Components.Schemas.PlayEventResponse) {
        self.init(id: event.id, track: Track(event.track), playedAt: event.playedAt)
    }
}
