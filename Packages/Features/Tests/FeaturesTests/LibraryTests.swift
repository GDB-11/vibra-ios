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
    }

    private let calls = Mutex(Calls())
    private let likedPages: [[Track]]
    private let writeError: (any Error)?

    init(likedPages: [[Track]] = [], writeError: (any Error)? = nil) {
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

    func entries(playlistID: String, cursor: String?) async throws -> Page<PlaylistEntry> { Page(items: []) }

    func addTrack(_ trackID: String, toPlaylist playlistID: String) async throws {
        if let writeError { throw writeError }
        calls.withLock { $0.added.append("\(trackID)>\(playlistID)") }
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
