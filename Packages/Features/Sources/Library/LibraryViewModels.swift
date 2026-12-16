import Domain
import Foundation
import Observation

@Observable
@MainActor
public final class LibraryViewModel {
    public enum Section: CaseIterable, Hashable, Sendable {
        case playlists
        case likes
        case history
        case purchases
        case downloads
    }

    public var section: Section = .playlists {
        didSet {
            // Lo que se estaba reuniendo era de la sección anterior.
            if section != oldValue { queueLoader.cancel() }
        }
    }
    public let queueLoader = QueueLoader()
    public private(set) var isCreatingPlaylist = false
    public private(set) var createErrorMessage: String?
    public let playlists: PagedList<Playlist>
    public let likedTracks: PagedList<Track>
    public let history: PagedList<PlayEvent>
    public let purchases: PagedList<PurchasedItem>
    /// Derechos leídos por esta pantalla, por si los compartidos todavía no están.
    private var loadedEntitlements: LoadState<Entitlements> = .idle

    private let repository: any LibraryRepository
    private let likes: LikesStore?
    private let billing: any BillingRepository
    private let catalog: any CatalogRepository
    private let shuffle: @Sendable ([Track]) -> [Track]
    private let entitlements: (any EntitlementsProviding)?
    private let downloads: (any DownloadsControlling)?

    public init(
        section: Section = .playlists,
        repository: any LibraryRepository,
        billing: any BillingRepository,
        catalog: any CatalogRepository,
        tracks: any TrackListRepository,
        likes: LikesStore? = nil,
        entitlements: (any EntitlementsProviding)? = nil,
        downloads: (any DownloadsControlling)? = nil,
        shuffle: @escaping @Sendable ([Track]) -> [Track] = { $0.shuffled() }
    ) {
        self.section = section
        self.repository = repository
        self.catalog = catalog
        self.shuffle = shuffle
        self.downloads = downloads
        playlists = PagedList { try await repository.playlists(cursor: $0) }
        likedTracks = PagedList(isPlayable: { !$0.isLocked }) { cursor in
            let page = try await repository.likedTracks(cursor: cursor)
            // Lo que está en esta lista tiene me gusta, aunque los corazones aún no se hayan leído.
            await likes?.noteLiked(page.items.map(\.id))
            return page
        }
        history = PagedList(isPlayable: { !$0.track.isLocked }) { try await repository.history(cursor: $0) }
        let purchased = PurchasedCatalog(billing: billing, catalog: catalog, tracks: tracks)
        purchases = PagedList(isPlayable: { item in
            switch item {
            case .album(let album): !album.isLocked
            case .track(let track): !track.isLocked
            }
        }) { try await purchased.page(cursor: $0) }
        self.billing = billing
        self.likes = likes
        self.entitlements = entitlements
    }

    // MARK: - Crear una lista

    public func canCreatePlaylist(named name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // El backend admite hasta 100 caracteres.
        return !isCreatingPlaylist && !name.isEmpty && name.utf16.count <= 100
    }

    /// La lista creada, o `nil` si no se creó.
    public func createPlaylist(named name: String) async -> Playlist? {
        guard canCreatePlaylist(named: name) else { return nil }
        isCreatingPlaylist = true
        createErrorMessage = nil
        defer { isCreatingPlaylist = false }
        do {
            return try await repository.createPlaylist(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } catch is CancellationError {
            return nil
        } catch {
            createErrorMessage = String(localized: "No se pudo crear la lista.")
            return nil
        }
    }

    public func dismissCreateError() { createErrorMessage = nil }

    /// Lo descargado sale del dispositivo: no se carga de la red y se ve sin conexión.
    public var downloadedTracks: [Track] { downloads?.tracks.map(\.track) ?? [] }

    // MARK: - Reproducir y Aleatorio

    /// La sección visible tiene algo que reproducir. En Listas, los botones van dentro de cada lista.
    public var canPlaySection: Bool {
        switch section {
        case .playlists: false
        case .likes: likedTracks.containsPlayable
        case .history: history.containsPlayable
        case .purchases: purchases.containsPlayable
        case .downloads: !readyDownloads.isEmpty
        }
    }

    /// Cambia cuando hay que volver a llamar a `findPlayableTracks()`.
    public var playableCheckID: String {
        func id<Item>(_ list: PagedList<Item>) -> String {
            "\(section)|\(list.loadCount)|\(list.nextCursor ?? "")"
        }
        return switch section {
        case .playlists, .downloads: "\(section)"
        case .likes: id(likedTracks)
        case .history: id(history)
        case .purchases: id(purchases)
        }
    }

    public func findPlayableTracks() async {
        switch section {
        case .playlists, .downloads: break
        case .likes: await likedTracks.findPlayableBeyondLoaded()
        case .history: await history.findPlayableBeyondLoaded()
        case .purchases: await purchases.findPlayableBeyondLoaded()
        }
    }

    /// La cola de la sección visible, con todas sus páginas. `nil` si no hay que reproducir nada.
    public func queue(shuffled: Bool) async -> [Track]? {
        let section = section
        let shuffle = shuffle
        return await queueLoader.resolve {
            let tracks = try await self.playableTracks(in: section)
            return shuffled ? shuffle(tracks) : tracks
        }
    }

    private var readyDownloads: [Track] {
        downloadedTracks.filter { downloads?.state(for: $0.id) == .ready }
    }

    private func playableTracks(in section: Section) async throws -> [Track] {
        let tracks: [Track]
        switch section {
        case .playlists:
            return []
        case .downloads:
            // El candado de una descarga lo decide su periodo, no `isLocked`.
            return readyDownloads
        case .likes:
            tracks = try await likedTracks.allItems()
        case .history:
            tracks = try await history.allItems().map(\.track)
        case .purchases:
            var purchased: [Track] = []
            for item in try await purchases.allItems() {
                switch item {
                case .track(let track):
                    purchased.append(track)
                case .album(let album):
                    do {
                        purchased += try await catalog.tracks(albumID: album.id)
                    } catch ContentError.notFound {
                        continue
                    }
                }
            }
            tracks = purchased
        }
        var seen = Set<String>()
        return tracks.filter { !$0.isLocked && seen.insert($0.id).inserted }
    }

    /// Cambia cuando se marca o quita un me gusta: la lista se vuelve a pedir.
    public var likesChangeCount: Int { likes?.changeCount ?? 0 }

    /// Derechos actuales: la pantalla recarga cuando cambian, porque el backend decide los candados.
    public var currentEntitlements: Entitlements? { entitlements?.entitlements }

    /// Estado de la suscripción según el backend; `nil` mientras no se conozca.
    public var subscriptionEntitlements: Entitlements? {
        entitlements?.entitlements ?? loadedEntitlements.value
    }

    public var subscriptionFailed: Bool {
        subscriptionEntitlements == nil && loadedEntitlements.hasFailed
    }

    /// Las secciones cargan y fallan por separado. «Mis compras» pide cada elemento comprado
    /// al catálogo, así que solo se carga cuando está a la vista.
    public func load() async {
        async let loadedPlaylists: Void = playlists.load()
        async let loadedLikes: Void = likedTracks.load()
        async let loadedHistory: Void = history.load()
        _ = await (loadedPlaylists, loadedLikes, loadedHistory)
        if section == .purchases { await loadPurchasesSection() }
    }

    /// Recarga solo la sección visible, al cambiar a ella.
    public func loadCurrentSection() async {
        switch section {
        case .playlists: await playlists.load()
        case .likes: await likedTracks.load()
        case .history: await history.load()
        case .purchases: await loadPurchasesSection()
        case .downloads: break
        }
    }

    private func loadPurchasesSection() async {
        async let loadedPurchases: Void = purchases.load()
        await loadSubscription()
        await loadedPurchases
    }

    public func loadSubscription() async {
        await entitlements?.refresh()
        guard entitlements?.entitlements == nil else { return }
        loadedEntitlements = loadedEntitlements.reloading
        do {
            loadedEntitlements = .loaded(try await billing.entitlements())
        } catch is CancellationError {
            return
        } catch {
            if loadedEntitlements.value == nil { loadedEntitlements = .failed }
        }
    }
}

@Observable
@MainActor
public final class PlaylistDetailViewModel {
    public private(set) var state: LoadState<Playlist> = .idle
    public private(set) var loadError: ContentError?
    public private(set) var removeErrorMessage: String?
    /// Fallo al renombrar o eliminar la lista.
    public private(set) var editErrorMessage: String?
    public private(set) var isEditing = false
    public let entries: PagedList<PlaylistEntry>
    public let queueLoader = QueueLoader()

    private let playlistID: String
    private let repository: any LibraryRepository
    private let entitlements: (any EntitlementsProviding)?
    private let shuffle: @Sendable ([Track]) -> [Track]

    public init(
        playlistID: String,
        repository: any LibraryRepository,
        entitlements: (any EntitlementsProviding)? = nil,
        shuffle: @escaping @Sendable ([Track]) -> [Track] = { $0.shuffled() }
    ) {
        self.playlistID = playlistID
        self.repository = repository
        self.entitlements = entitlements
        self.shuffle = shuffle
        entries = PagedList(isPlayable: { !$0.track.isLocked }) {
            try await repository.entries(playlistID: playlistID, cursor: $0)
        }
    }

    public var canPlay: Bool { entries.containsPlayable }

    /// Cambia cuando hay que volver a llamar a `findPlayableTracks()`.
    public var playableCheckID: String { "\(entries.loadCount)|\(entries.nextCursor ?? "")" }

    public func findPlayableTracks() async {
        await entries.findPlayableBeyondLoaded()
    }

    /// Las canciones de la lista, con todas sus páginas. `nil` si no hay que reproducir nada.
    public func queue(shuffled: Bool) async -> [Track]? {
        let entries = entries
        let shuffle = shuffle
        return await queueLoader.resolve {
            let tracks = try await entries.allItems().map(\.track).filter { !$0.isLocked }
            return shuffled ? shuffle(tracks) : tracks
        }
    }

    public func remove(_ entry: PlaylistEntry) async {
        removeErrorMessage = nil
        do {
            try await repository.removeEntry(entry.id, fromPlaylist: playlistID)
        } catch is CancellationError {
            return
        } catch ContentError.notFound {
            // Ya no estaba: la pantalla se pone al día igual.
        } catch {
            removeErrorMessage = String(localized: "No se pudo quitar la canción de la lista.")
            return
        }
        queueLoader.cancel()
        entries.remove(id: entry.id)
        // El número de canciones lo da el backend.
        await loadPlaylist()
    }

    public func dismissRemoveError() { removeErrorMessage = nil }

    // MARK: - Renombrar, eliminar y reordenar

    /// Longitud máxima que admite el backend.
    private static let maxNameLength = 100

    public func canRename(to name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !isEditing && !name.isEmpty && name.utf16.count <= Self.maxNameLength
    }

    public func rename(to name: String) async {
        guard canRename(to: name) else { return }
        isEditing = true
        editErrorMessage = nil
        defer { isEditing = false }
        do {
            state = .loaded(try await repository.renamePlaylist(
                id: playlistID, to: name.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        } catch is CancellationError {
            return
        } catch {
            editErrorMessage = String(localized: "No se pudo renombrar la lista.")
        }
    }

    /// `true` si la lista ya no existe y hay que salir de la pantalla.
    public func delete() async -> Bool {
        guard !isEditing else { return false }
        isEditing = true
        editErrorMessage = nil
        defer { isEditing = false }
        do {
            try await repository.deletePlaylist(id: playlistID)
        } catch is CancellationError {
            return false
        } catch ContentError.notFound {
            // Ya estaba borrada.
        } catch {
            editErrorMessage = String(localized: "No se pudo eliminar la lista.")
            return false
        }
        queueLoader.cancel()
        return true
    }

    public func dismissEditError() { editErrorMessage = nil }

    public func makeReorderViewModel() -> ReorderPlaylistViewModel {
        queueLoader.cancel()
        return ReorderPlaylistViewModel(playlistID: playlistID, repository: repository)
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
