import Domain
import Foundation
import Synchronization
import Testing

import LibraryFeature

/// Compras y derechos configurables.
private struct FakeBilling: BillingRepository {
    var records: [PurchaseRecord] = []
    var current: Result<Entitlements, BillingError> = .success(Entitlements(hasActiveSubscription: false))
    var purchasesError: BillingError?

    func entitlements() async throws -> Entitlements { try current.get() }
    func plans() async throws -> [Plan] { [] }
    func purchases(cursor: String?) async throws -> Page<PurchaseRecord> {
        if let purchasesError { throw purchasesError }
        return Page(items: records)
    }
    func subscribe(toPlan id: Plan.ID) async throws -> BillingOutcome { .completed }
    func purchaseTrack(_ track: Track) async throws -> BillingOutcome { .completed }
    func purchaseAlbum(_ album: Album) async throws -> BillingOutcome { .completed }
    func restorePurchases() async throws -> Entitlements { try current.get() }
    func cancelSubscription() async throws -> Entitlements { try current.get() }
}

private func purchase(_ id: String, _ type: PurchaseRecord.ItemType, _ itemID: String) -> PurchaseRecord {
    PurchaseRecord(
        id: id, itemType: type, itemID: itemID,
        price: Money(cents: 100, currencyCode: "PEN"), purchasedAt: Date(timeIntervalSince1970: 0)
    )
}

@MainActor
private func makeViewModel(
    repository: any LibraryRepository = FakeLibrary(),
    billing: FakeBilling = FakeBilling()
) -> LibraryViewModel {
    LibraryViewModel(
        repository: repository,
        billing: billing,
        catalog: SampleCatalogRepository(),
        tracks: SampleTrackListRepository()
    )
}

/// Biblioteca configurable que recuerda lo que se le pide cambiar.
private final class FakeLibrary: LibraryRepository {
    struct Calls {
        var liked: [String] = []
        var unliked: [String] = []
        var created: [String] = []
        var added: [String] = []
        var removed: [String] = []
        var renamed: [String] = []
        var deleted: [String] = []
        var moved: [String] = []
    }

    private let calls = Mutex(Calls())
    private let likedPages: [[Track]]
    private let writeError: (any Error)?
    private let playlistEntries: [PlaylistEntry]

    init(likedPages: [[Track]] = [], writeError: (any Error)? = nil, playlistEntries: [PlaylistEntry] = []) {
        self.playlistEntries = playlistEntries
        self.likedPages = likedPages
        self.writeError = writeError
    }

    var recorded: Calls { calls.withLock { $0 } }

    func playlists(cursor: String?) async throws -> Page<Playlist> { Page(items: []) }

    func playlist(id: String) async throws -> Playlist { throw ContentError.notFound }

    func createPlaylist(name: String) async throws -> Playlist {
        calls.withLock { $0.created.append(name) }
        return Playlist(id: "nueva", name: name, trackCount: 0, artworkHue: 0)
    }

    func entries(playlistID: String, cursor: String?) async throws -> Page<PlaylistEntry> {
        Page(items: playlistEntries)
    }

    func addTrack(_ trackID: String, toPlaylist playlistID: String) async throws {
        if let writeError { throw writeError }
        calls.withLock { $0.added.append("\(trackID)>\(playlistID)") }
    }

    func renamePlaylist(id: String, to name: String) async throws -> Playlist {
        if let writeError { throw writeError }
        calls.withLock { $0.renamed.append(name) }
        return Playlist(id: id, name: name, trackCount: 0, artworkHue: 0)
    }

    func deletePlaylist(id: String) async throws {
        if let writeError { throw writeError }
        calls.withLock { $0.deleted.append(id) }
    }

    func moveEntry(_ entryID: String, inPlaylist playlistID: String, to position: Int) async throws {
        if let writeError { throw writeError }
        calls.withLock { $0.moved.append("\(entryID)@\(position)") }
    }

    func removeEntry(_ entryID: String, fromPlaylist playlistID: String) async throws {
        if let writeError { throw writeError }
        calls.withLock { $0.removed.append("\(entryID)<\(playlistID)") }
    }

    func likedTracks(cursor: String?) async throws -> Page<Track> {
        let index = cursor.flatMap(Int.init) ?? 0
        guard likedPages.indices.contains(index) else { return Page(items: []) }
        let next = index + 1 < likedPages.count ? String(index + 1) : nil
        return Page(items: likedPages[index], nextCursor: next)
    }

    func setTrackLiked(_ isLiked: Bool, trackID: String) async throws {
        if let writeError { throw writeError }
        calls.withLock {
            if isLiked { $0.liked.append(trackID) } else { $0.unliked.append(trackID) }
        }
    }

    func history(cursor: String?) async throws -> Page<PlayEvent> { throw ContentError.offline }

    func recordPlay(trackID: String, playedMs: Int) async throws {}
}

@MainActor
struct LibraryTests {
    private let tracks = Array(SampleData.tracks.prefix(3))

    @Test func losMeGustaSeLeenDeTodasLasPaginas() async {
        let likes = LikesStore(repository: FakeLibrary(likedPages: [[tracks[0]], [tracks[1]]]))

        await likes.refresh()

        #expect(likes.likedIDs == [tracks[0].id, tracks[1].id])
    }

    @Test func elCorazonMarcaYDesmarca() async {
        let library = FakeLibrary()
        let likes = LikesStore(repository: library)

        await likes.toggle("a")
        #expect(likes.isLiked("a"))
        await likes.toggle("a")

        #expect(!likes.isLiked("a"))
        #expect(library.recorded.liked == ["a"])
        #expect(library.recorded.unliked == ["a"])
        #expect(likes.changeCount == 2)
    }

    @Test func siElBackendFallaElCorazonVuelveAtras() async {
        let likes = LikesStore(repository: FakeLibrary(writeError: ContentError.offline))

        await likes.toggle("a")

        #expect(!likes.isLiked("a"))
        #expect(likes.errorMessage != nil)
        #expect(likes.changeCount == 0)
    }

    @Test func alCerrarSesionSeOlvidanLosMeGusta() async {
        let likes = LikesStore(repository: FakeLibrary())
        await likes.toggle("a")

        likes.clear()

        #expect(likes.likedIDs.isEmpty)
    }

    @Test func unaSeccionQueFallaNoImpideLasDemas() async {
        let viewModel = makeViewModel(repository: FakeLibrary(likedPages: [[tracks[0]]]))

        await viewModel.load()

        #expect(viewModel.history.state.hasFailed)
        #expect(viewModel.history.loadError == .offline)
        #expect(viewModel.likedTracks.state.value == [tracks[0]])
        #expect(viewModel.playlists.state.value?.isEmpty == true)
    }

    @Test func laPaginaSiguienteSeAnade() async {
        let viewModel = makeViewModel(repository: FakeLibrary(likedPages: [[tracks[0]], [tracks[1]]]))
        await viewModel.load()

        await viewModel.likedTracks.loadNextPage()

        #expect(viewModel.likedTracks.state.value == [tracks[0], tracks[1]])
        #expect(viewModel.likedTracks.nextCursor == nil)
    }

    @Test func crearUnaListaLeAnadeLaCancion() async {
        let library = FakeLibrary()
        let viewModel = AddToPlaylistViewModel(trackID: "a", repository: library)
        viewModel.newName = "  Viaje  "

        let didAdd = await viewModel.createAndAdd()

        #expect(didAdd)
        #expect(library.recorded.created == ["Viaje"])
        #expect(library.recorded.added == ["a>nueva"])
    }

    @Test(arguments: ["", "   ", String(repeating: "a", count: 101)])
    func noSeCreaUnaListaConUnNombreNoValido(name: String) async {
        let library = FakeLibrary()
        let viewModel = AddToPlaylistViewModel(trackID: "a", repository: library)
        viewModel.newName = name

        let didAdd = await viewModel.createAndAdd()

        #expect(!didAdd)
        #expect(library.recorded.created.isEmpty)
    }

    @Test func unaListaLlenaSeAvisa() async {
        let viewModel = AddToPlaylistViewModel(trackID: "a", repository: FakeLibrary(writeError: PlaylistFullError()))

        let didAdd = await viewModel.add(to: "lista")

        #expect(!didAdd)
        #expect(viewModel.errorMessage == "Esta lista ya está llena.")
    }

    @Test func misComprasMuestraAlbumesYPistasEnOrden() async {
        let album = SampleData.albums[0]
        let viewModel = makeViewModel(billing: FakeBilling(records: [
            purchase("p1", .track, tracks[0].id),
            purchase("p2", .album, album.id)
        ]))
        viewModel.section = .purchases

        await viewModel.loadCurrentSection()

        #expect(viewModel.purchases.state.value == [.track(tracks[0]), .album(album)])
    }

    @Test func misComprasSoloSeCargaCuandoEstaALaVista() async {
        let viewModel = makeViewModel()

        await viewModel.load()

        #expect(viewModel.purchases.state.value == nil)
    }

    @Test func laSuscripcionVieneDeLosDerechosDelBackend() async {
        let current = Entitlements(
            hasActiveSubscription: true,
            subscription: SubscriptionState(
                planID: "plan", interval: .annual, status: .active,
                currentPeriodEnd: Date(timeIntervalSince1970: 1_800_000_000), cancelsAtPeriodEnd: false
            )
        )
        let viewModel = makeViewModel(billing: FakeBilling(current: .success(current)))
        viewModel.section = .purchases

        await viewModel.load()

        #expect(viewModel.subscriptionEntitlements == current)
        #expect(!viewModel.subscriptionFailed)
    }

    @Test func unFalloDeLasComprasNoOcultaLaSuscripcion() async {
        let viewModel = makeViewModel(billing: FakeBilling(purchasesError: .offline))
        viewModel.section = .purchases

        await viewModel.loadCurrentSection()

        #expect(viewModel.purchases.loadError == .offline)
        #expect(viewModel.subscriptionEntitlements != nil)
    }

    @Test func siNoSeLeenLosDerechosSeOfreceReintentar() async {
        let viewModel = makeViewModel(billing: FakeBilling(current: .failure(.offline)))
        viewModel.section = .purchases

        await viewModel.loadCurrentSection()

        #expect(viewModel.subscriptionFailed)
    }
}

@MainActor
struct LibraryDownloadsTests {
    private func makeViewModel(_ downloads: SampleDownloads?) -> LibraryViewModel {
        LibraryViewModel(
            repository: SampleLibraryRepository(),
            billing: SampleBillingRepository(),
            catalog: SampleCatalogRepository(),
            tracks: SampleTrackListRepository(),
            downloads: downloads
        )
    }

    @Test func descargasMuestraLoGuardadoEnElDispositivo() throws {
        let track = try #require(SampleData.tracks.first)
        let viewModel = makeViewModel(SampleDownloads(tracks: [DownloadedTrack(track: track, availableUntil: nil)]))

        #expect(viewModel.downloadedTracks == [track])
    }

    @Test func alQuitarUnaDescargaDesapareceDeLaSeccion() throws {
        let track = try #require(SampleData.tracks.first)
        let downloads = SampleDownloads(tracks: [DownloadedTrack(track: track, availableUntil: nil)])
        let viewModel = makeViewModel(downloads)

        downloads.remove(trackID: track.id)

        #expect(viewModel.downloadedTracks.isEmpty)
    }

    @Test func sinDescargasLaSeccionEstaVacia() {
        #expect(makeViewModel(nil).downloadedTracks.isEmpty)
    }
}

// MARK: - Reproducir y Aleatorio (VIBR2-1272)

private func queueTrack(_ id: String, locked: Bool = false) -> Track {
    Track(
        id: id, title: id, albumID: "album", albumTitle: "Álbum", artistName: "Artista",
        number: 1, durationSeconds: 180, price: Money(cents: 100, currencyCode: "PEN"),
        storeProductID: nil, isLocked: locked, artworkHue: 0
    )
}

/// Página `index` de `pages`, con el índice siguiente como cursor.
private func queuePage<Item: Sendable>(_ pages: [[Item]], cursor: String?) -> Page<Item> {
    let index = cursor.flatMap(Int.init) ?? 0
    guard pages.indices.contains(index) else { return Page(items: []) }
    let next = index + 1 < pages.count ? String(index + 1) : nil
    return Page(items: pages[index], nextCursor: next)
}

private struct QueueLibrary: LibraryRepository {
    var liked: [[Track]] = []
    var played: [[PlayEvent]] = []
    var playlistEntries: [[PlaylistEntry]] = []
    /// La página de me gusta con este cursor falla.
    var failingLikesCursor: String?
    var failsMoves = false

    func playlists(cursor: String?) async throws -> Page<Playlist> { Page(items: []) }
    func playlist(id: String) async throws -> Playlist {
        Playlist(id: id, name: "Lista", trackCount: 0, artworkHue: 0)
    }
    func createPlaylist(name: String) async throws -> Playlist { throw ContentError.unexpected }
    func entries(playlistID: String, cursor: String?) async throws -> Page<PlaylistEntry> {
        queuePage(playlistEntries, cursor: cursor)
    }
    func addTrack(_ trackID: String, toPlaylist playlistID: String) async throws {}
    func removeEntry(_ entryID: String, fromPlaylist playlistID: String) async throws {}
    func renamePlaylist(id: String, to name: String) async throws -> Playlist { throw ContentError.unexpected }
    func deletePlaylist(id: String) async throws {}
    func moveEntry(_ entryID: String, inPlaylist playlistID: String, to position: Int) async throws {
        if failsMoves { throw ContentError.offline }
    }
    func likedTracks(cursor: String?) async throws -> Page<Track> {
        if let failingLikesCursor, cursor == failingLikesCursor { throw ContentError.offline }
        return queuePage(liked, cursor: cursor)
    }
    func setTrackLiked(_ isLiked: Bool, trackID: String) async throws {}
    func history(cursor: String?) async throws -> Page<PlayEvent> { queuePage(played, cursor: cursor) }
    func recordPlay(trackID: String, playedMs: Int) async throws {}
}

@MainActor
struct LibraryQueueTests {
    private let a = queueTrack("a")
    private let b = queueTrack("b")
    private let c = queueTrack("c")
    private let locked = queueTrack("x", locked: true)

    private func viewModel(
        _ repository: QueueLibrary,
        section: LibraryViewModel.Section,
        billing: FakeBilling = FakeBilling()
    ) async -> LibraryViewModel {
        let viewModel = LibraryViewModel(
            repository: repository,
            billing: billing,
            catalog: SampleCatalogRepository(),
            tracks: SampleTrackListRepository(),
            shuffle: { $0.reversed() }
        )
        viewModel.section = section
        await viewModel.load()
        return viewModel
    }

    @Test func unaPantallaDeComprasCargaSusCompras() async {
        let album = SampleData.albums[0]
        let viewModel = LibraryViewModel(
            section: .purchases,
            repository: QueueLibrary(),
            billing: FakeBilling(records: [purchase("p1", .album, album.id)]),
            catalog: SampleCatalogRepository(),
            tracks: SampleTrackListRepository()
        )

        await viewModel.loadCurrentSection()

        #expect(viewModel.purchases.state.value == [.album(album)])
    }

    @Test func unaPantallaDeHistorialSoloCargaElHistorial() async {
        let viewModel = LibraryViewModel(
            section: .history,
            repository: QueueLibrary(),
            billing: FakeBilling(),
            catalog: SampleCatalogRepository(),
            tracks: SampleTrackListRepository()
        )

        await viewModel.loadCurrentSection()

        #expect(viewModel.history.state.value != nil)
        #expect(viewModel.likedTracks.state.value == nil)
        #expect(viewModel.playlists.state.value == nil)
        #expect(viewModel.purchases.state.value == nil)
    }

    @Test func quitarDeLaListaSacaSoloEsaEntrada() async {
        let repository = QueueLibrary(playlistEntries: [[
            PlaylistEntry(id: "e1", track: a), PlaylistEntry(id: "e2", track: a)
        ]])
        let viewModel = PlaylistDetailViewModel(playlistID: "lista", repository: repository)
        await viewModel.load()

        await viewModel.remove(PlaylistEntry(id: "e1", track: a))

        #expect(viewModel.entries.state.value?.map(\.id) == ["e2"])
        #expect(viewModel.removeErrorMessage == nil)
    }

    @Test func siFallaAlQuitarSeAvisa() async {
        let viewModel = PlaylistDetailViewModel(
            playlistID: "lista", repository: FakeLibrary(writeError: ContentError.offline)
        )

        await viewModel.remove(PlaylistEntry(id: "e1", track: a))

        #expect(viewModel.removeErrorMessage == "No se pudo quitar la canción de la lista.")
    }

    @Test func renombrarGuardaElNombreSinEspacios() async {
        let repository = FakeLibrary()
        let viewModel = PlaylistDetailViewModel(playlistID: "lista", repository: repository)

        await viewModel.rename(to: "  Playa  ")

        #expect(repository.recorded.renamed == ["Playa"])
        #expect(viewModel.state.value?.name == "Playa")
    }

    @Test func noSeRenombraConUnNombreVacio() async {
        let repository = FakeLibrary()
        let viewModel = PlaylistDetailViewModel(playlistID: "lista", repository: repository)

        await viewModel.rename(to: "   ")

        #expect(repository.recorded.renamed.isEmpty)
    }

    @Test func eliminarLaListaPermiteSalir() async {
        let repository = FakeLibrary()
        let viewModel = PlaylistDetailViewModel(playlistID: "lista", repository: repository)

        #expect(await viewModel.delete())
        #expect(repository.recorded.deleted == ["lista"])
    }

    @Test func siFallaAlEliminarNoSeSale() async {
        let viewModel = PlaylistDetailViewModel(
            playlistID: "lista", repository: FakeLibrary(writeError: ContentError.offline)
        )

        #expect(await viewModel.delete() == false)
        #expect(viewModel.editErrorMessage == "No se pudo eliminar la lista.")
    }

    @Test func moverHaciaAbajoYHaciaArribaGuardaElNuevoIndice() async {
        let repository = QueueLibrary(playlistEntries: [
            [PlaylistEntry(id: "e1", track: a), PlaylistEntry(id: "e2", track: b)],
            [PlaylistEntry(id: "e3", track: c)]
        ])
        let viewModel = PlaylistDetailViewModel(playlistID: "lista", repository: repository)
            .makeReorderViewModel()
        await viewModel.load()

        await viewModel.move(from: 0, to: 3)
        #expect(viewModel.state.value?.map(\.id) == ["e2", "e3", "e1"])

        await viewModel.move(from: 2, to: 0)
        #expect(viewModel.state.value?.map(\.id) == ["e1", "e2", "e3"])
    }

    @Test func elIndiceEnviadoEsElFinal() async {
        let repository = FakeLibrary(playlistEntries: [
            PlaylistEntry(id: "e1", track: a), PlaylistEntry(id: "e2", track: b), PlaylistEntry(id: "e3", track: c)
        ])
        let viewModel = PlaylistDetailViewModel(playlistID: "lista", repository: repository)
            .makeReorderViewModel()
        await viewModel.load()

        // Hacia abajo, `onMove` cuenta la fila que todavía no se ha sacado.
        await viewModel.move(from: 0, to: 3)
        // Hacia arriba, el destino ya es el índice final.
        await viewModel.move(from: 2, to: 1)
        // Soltar en el mismo sitio no envía nada.
        await viewModel.move(from: 1, to: 2)

        #expect(repository.recorded.moved == ["e1@2", "e1@1"])
    }

    @Test func siFallaAlMoverSeVuelveAlOrdenDelBackend() async {
        let repository = QueueLibrary(
            playlistEntries: [[PlaylistEntry(id: "e1", track: a), PlaylistEntry(id: "e2", track: b)]],
            failsMoves: true
        )
        let viewModel = PlaylistDetailViewModel(playlistID: "lista", repository: repository)
            .makeReorderViewModel()
        await viewModel.load()

        await viewModel.move(from: 0, to: 2)

        #expect(viewModel.state.value?.map(\.id) == ["e1", "e2"])
        #expect(viewModel.errorMessage == "No se pudo guardar el orden.")
    }

    @Test func crearUnaListaGuardaElNombreSinEspacios() async {
        let repository = FakeLibrary()
        let viewModel = makeViewModel(repository)

        let playlist = await viewModel.createPlaylist(named: "  Viaje  ")

        #expect(playlist?.name == "Viaje")
        #expect(repository.recorded.created == ["Viaje"])
    }

    @Test func noSeCreaUnaListaSinNombre() async {
        let repository = FakeLibrary()
        let viewModel = makeViewModel(repository)

        #expect(await viewModel.createPlaylist(named: "   ") == nil)
        #expect(repository.recorded.created.isEmpty)
    }

    @Test func siFallaAlCrearSeAvisa() async {
        let viewModel = makeViewModel(QueueLibrary())

        #expect(await viewModel.createPlaylist(named: "Viaje") == nil)
        #expect(viewModel.createErrorMessage == "No se pudo crear la lista.")
    }

    private func makeViewModel(_ repository: any LibraryRepository) -> LibraryViewModel {
        LibraryViewModel(
            repository: repository,
            billing: FakeBilling(),
            catalog: SampleCatalogRepository(),
            tracks: SampleTrackListRepository()
        )
    }

    @Test func reproducirRespetaElOrdenYLeeTodasLasPaginas() async {
        let viewModel = await viewModel(QueueLibrary(liked: [[a, b], [c]]), section: .likes)

        #expect(viewModel.likedTracks.state.value == [a, b])
        #expect(await viewModel.queue(shuffled: false) == [a, b, c])
    }

    @Test func aleatorioIncluyeTodasUnaVez() async {
        let viewModel = await viewModel(QueueLibrary(liked: [[a, b], [c]]), section: .likes)

        #expect(await viewModel.queue(shuffled: true) == [c, b, a])
    }

    @Test func lasBloqueadasQuedanFuera() async {
        let viewModel = await viewModel(QueueLibrary(liked: [[a, locked, b]]), section: .likes)

        #expect(await viewModel.queue(shuffled: false) == [a, b])
    }

    @Test func unaSeccionVaciaNoMuestraLosBotones() async {
        let viewModel = await viewModel(QueueLibrary(), section: .likes)

        #expect(!viewModel.canPlaySection)
        #expect(await viewModel.queue(shuffled: false) == nil)
    }

    @Test func unaSeccionSoloConBloqueadasNoMuestraLosBotones() async {
        let viewModel = await viewModel(QueueLibrary(liked: [[locked]]), section: .likes)

        #expect(!viewModel.canPlaySection)
    }

    @Test func siLoReproducibleEstaEnOtraPaginaSeMuestranLosBotones() async {
        let viewModel = await viewModel(QueueLibrary(liked: [[locked], [a]]), section: .likes)
        #expect(!viewModel.canPlaySection)

        await viewModel.findPlayableTracks()

        #expect(viewModel.canPlaySection)
    }

    @Test func siFallaUnaPaginaNoSeReproduceUnaColaIncompleta() async {
        let viewModel = await viewModel(
            QueueLibrary(liked: [[a], [b]], failingLikesCursor: "1"), section: .likes
        )

        #expect(await viewModel.queue(shuffled: false) == nil)
        #expect(viewModel.queueLoader.error == .offline)
    }

    @Test func unaCancionRepetidaEnElHistorialEntraUnaVez() async {
        let date = Date(timeIntervalSince1970: 0)
        let viewModel = await viewModel(
            QueueLibrary(played: [
                [PlayEvent(id: "1", track: b, playedAt: date), PlayEvent(id: "2", track: a, playedAt: date)],
                [PlayEvent(id: "3", track: b, playedAt: date)]
            ]),
            section: .history
        )

        #expect(await viewModel.queue(shuffled: false) == [b, a])
    }

    @Test func unAlbumCompradoAportaSusCanciones() async throws {
        let album = SampleData.albums[0]
        let expected = try await SampleCatalogRepository().tracks(albumID: album.id).filter { !$0.isLocked }
        let viewModel = await viewModel(
            QueueLibrary(),
            section: .purchases,
            billing: FakeBilling(records: [purchase("p1", .album, album.id)])
        )

        let queue = await viewModel.queue(shuffled: false)

        #expect(queue == (expected.isEmpty ? nil : expected))
    }

    @Test func unaListaSeReproduceConTodasSusPaginas() async {
        let repository = QueueLibrary(playlistEntries: [
            [PlaylistEntry(id: "1", track: c), PlaylistEntry(id: "2", track: locked)],
            [PlaylistEntry(id: "3", track: a), PlaylistEntry(id: "4", track: b)]
        ])
        let viewModel = PlaylistDetailViewModel(
            playlistID: "lista", repository: repository, shuffle: { $0.reversed() }
        )
        await viewModel.load()

        #expect(viewModel.canPlay)
        #expect(await viewModel.queue(shuffled: false) == [c, a, b])
        #expect(await viewModel.queue(shuffled: true) == [b, a, c])
    }
}
