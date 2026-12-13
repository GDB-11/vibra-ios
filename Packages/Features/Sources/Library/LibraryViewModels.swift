import Domain
import Observation

@Observable
@MainActor
public final class LibraryViewModel {
    public enum Section: Hashable, Sendable {
        case playlists
        case likes
        case history
    }

    public var section: Section = .playlists
    public let playlists: PagedList<Playlist>
    public let likedTracks: PagedList<Track>
    public let history: PagedList<PlayEvent>

    private let likes: LikesStore?
    private let entitlements: (any EntitlementsProviding)?

    public init(
        repository: any LibraryRepository,
        likes: LikesStore? = nil,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        playlists = PagedList { try await repository.playlists(cursor: $0) }
        likedTracks = PagedList { cursor in
            let page = try await repository.likedTracks(cursor: cursor)
            // Lo que está en esta lista tiene me gusta, aunque los corazones aún no se hayan leído.
            await likes?.noteLiked(page.items.map(\.id))
            return page
        }
        history = PagedList { try await repository.history(cursor: $0) }
        self.likes = likes
        self.entitlements = entitlements
    }

    /// Cambia cuando se marca o quita un me gusta: la lista se vuelve a pedir.
    public var likesChangeCount: Int { likes?.changeCount ?? 0 }

    /// Derechos actuales: la pantalla recarga cuando cambian, porque el backend decide los candados.
    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

    /// Las tres secciones cargan y fallan por separado.
    public func load() async {
        async let loadedPlaylists: Void = playlists.load()
        async let loadedLikes: Void = likedTracks.load()
        async let loadedHistory: Void = history.load()
        _ = await (loadedPlaylists, loadedLikes, loadedHistory)
    }

    /// Recarga solo la sección visible, al cambiar a ella.
    public func loadCurrentSection() async {
        switch section {
        case .playlists: await playlists.load()
        case .likes: await likedTracks.load()
        case .history: await history.load()
        }
    }
}

@Observable
@MainActor
public final class PlaylistDetailViewModel {
    public private(set) var state: LoadState<Playlist> = .idle
    public private(set) var loadError: ContentError?
    public let entries: PagedList<PlaylistEntry>

    private let playlistID: String
    private let repository: any LibraryRepository
    private let entitlements: (any EntitlementsProviding)?

    public init(
        playlistID: String,
        repository: any LibraryRepository,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        self.playlistID = playlistID
        self.repository = repository
        self.entitlements = entitlements
        entries = PagedList { try await repository.entries(playlistID: playlistID, cursor: $0) }
    }

    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

    public var loadErrorMessage: String? { loadError?.libraryMessage }

    public func load() async {
        async let loadedEntries: Void = entries.load()
        await loadPlaylist()
        await loadedEntries
    }

    private func loadPlaylist() async {
        state = state.reloading
        loadError = nil
        do {
            state = .loaded(try await repository.playlist(id: playlistID))
        } catch is CancellationError {
            return
        } catch {
            loadError = error as? ContentError ?? .unexpected
            if state.value == nil { state = .failed }
        }
    }
}

/// Hoja «Añadir a una lista» del menú de una canción.
@Observable
@MainActor
public final class AddToPlaylistViewModel {
    /// Longitud máxima que admite el backend.
    private static let maxNameLength = 100

    public var newName = ""
    public let playlists: PagedList<Playlist>
    public private(set) var isWorking = false
    public private(set) var errorMessage: String?

    private let trackID: String
    private let repository: any LibraryRepository

    public init(trackID: String, repository: any LibraryRepository) {
        self.trackID = trackID
        self.repository = repository
        playlists = PagedList { try await repository.playlists(cursor: $0) }
    }

    private var trimmedName: String {
        newName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var canCreate: Bool {
        !isWorking && !trimmedName.isEmpty && trimmedName.utf16.count <= Self.maxNameLength
    }

    /// `true` si la canción quedó en la lista.
    public func add(to playlistID: String) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        return await addTrack(to: playlistID)
    }

    /// Crea una lista con el nombre escrito y le añade la canción.
    public func createAndAdd() async -> Bool {
        guard canCreate else { return false }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }

        let playlist: Playlist
        do {
            playlist = try await repository.createPlaylist(name: trimmedName)
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = String(localized: "No se pudo crear la lista.")
            return false
        }
        // La lista ya existe: se vacía el campo para no crearla dos veces al reintentar.
        newName = ""
        let didAdd = await addTrack(to: playlist.id)
        if !didAdd {
            await playlists.load()
        }
        return didAdd
    }

    private func addTrack(to playlistID: String) async -> Bool {
        do {
            try await repository.addTrack(trackID, toPlaylist: playlistID)
            return true
        } catch is CancellationError {
            return false
        } catch is PlaylistFullError {
            errorMessage = String(localized: "Esta lista ya está llena.")
        } catch {
            errorMessage = String(localized: "No se pudo añadir la canción a la lista.")
        }
        return false
    }
}
