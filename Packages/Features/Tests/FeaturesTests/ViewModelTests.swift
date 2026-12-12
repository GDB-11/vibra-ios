import Domain
import Foundation
import Testing

import AuthFeature
import HomeFeature
import LibraryFeature
import PlayerFeature
import SearchFeature
import SettingsFeature
import SubscriptionFeature

@MainActor
struct ViewModelTests {
    @Test func accesoEntraConLosCamposCompletos() async {
        let viewModel = AuthViewModel(repository: SampleAuthRepository())
        viewModel.email = "ana@example.com"
        viewModel.password = "Secreta-1"

        let didEnter = await viewModel.submit()

        #expect(didEnter)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.password.isEmpty)
    }

    @Test(arguments: [AuthViewModel.Mode.login, .register])
    func accesoNoEntraConCamposVacios(mode: AuthViewModel.Mode) async {
        let viewModel = AuthViewModel(repository: SampleAuthRepository())
        viewModel.mode = mode

        let didEnter = await viewModel.submit()

        #expect(!didEnter)
        #expect(viewModel.errorMessage != nil)
    }

    @Test func accesoMuestraLosMensajesDelServidor() async {
        let viewModel = AuthViewModel(repository: FailingAuthRepository(error: .invalidInput(["Uno.", "Dos."])))
        viewModel.email = "ana@example.com"
        viewModel.password = "x"

        let didEnter = await viewModel.submit()

        #expect(!didEnter)
        #expect(viewModel.errorMessage == "Uno.\nDos.")
        #expect(viewModel.password == "x")
    }

    @Test func accesoPideEsperarSiHayDemasiadosIntentos() async {
        let viewModel = AuthViewModel(repository: FailingAuthRepository(error: .tooManyRequests))
        viewModel.email = "ana@example.com"
        viewModel.password = "x"

        let didEnter = await viewModel.submit()

        #expect(!didEnter)
        #expect(viewModel.errorMessage == "Demasiados intentos. Espera un momento e inténtalo de nuevo.")
    }

    @Test func inicioCargaLaPrimeraPagina() async {
        let viewModel = HomeViewModel(repository: StubTrackListRepository(pages: [nil: .success(firstPage)]))

        await viewModel.loadIfNeeded()

        #expect(viewModel.state.value == firstPage.items)
        #expect(viewModel.nextCursor == "dos")
        #expect(viewModel.loadErrorMessage == nil)
    }

    @Test func inicioAnadeLaPaginaSiguienteSinRepetirPistas() async {
        let second = Page(items: Array(SampleData.tracks[1...3]))
        let viewModel = HomeViewModel(
            repository: StubTrackListRepository(pages: [nil: .success(firstPage), "dos": .success(second)])
        )

        await viewModel.load()
        await viewModel.loadNextPage()

        #expect(viewModel.state.value == Array(SampleData.tracks[0...3]))
        #expect(viewModel.nextCursor == nil)
    }

    @Test func inicioMuestraElErrorDeCarga() async {
        let viewModel = HomeViewModel(repository: StubTrackListRepository(pages: [nil: .failure(.offline)]))

        await viewModel.load()

        #expect(viewModel.state.hasFailed)
        #expect(viewModel.loadError == .offline)
        #expect(viewModel.loadErrorMessage != nil)
    }

    @Test func siFallaLaPaginaSiguienteSeConservaLaLista() async {
        let viewModel = HomeViewModel(
            repository: StubTrackListRepository(pages: [nil: .success(firstPage), "dos": .failure(.unexpected)])
        )

        await viewModel.load()
        await viewModel.loadNextPage()

        #expect(viewModel.state.value == firstPage.items)
        #expect(viewModel.nextPageError == .unexpected)
        #expect(viewModel.nextCursor == "dos")
    }

    @Test func soloLosFallosDeReproduccionTienenAviso() throws {
        let track = try #require(SampleData.tracks.first)
        let playback = SamplePlaybackController(issue: .failed(track: track, reason: .notFound))
        let viewModel = PlayerViewModel(playback: playback, library: SampleLibraryRepository())

        #expect(PlayerViewModel.failureMessage(for: viewModel.issue) != nil)
        #expect(PlayerViewModel.failureMessage(for: .locked(track: track, hasPreview: true)) == nil)

        viewModel.dismissIssue()

        #expect(viewModel.issue == nil)
    }

    @Test func laHojaDeBloqueoNoOfreceUnaVistaPreviaQueNoExiste() throws {
        let track = try #require(SampleData.tracks.first)
        let viewModel = LockedContentViewModel(track: track, hasPreview: false, billing: SampleBillingRepository())

        #expect(!viewModel.hasPreview)
        #expect(viewModel.explanation.contains("No tiene vista previa"))
    }

    @Test func albumInexistenteTerminaEnError() async {
        let viewModel = AlbumDetailViewModel(
            albumID: "no-existe",
            catalog: SampleCatalogRepository(),
            library: SampleLibraryRepository()
        )

        await viewModel.load()

        #expect(viewModel.state.hasFailed)
    }

    @Test func artistaCargaSusAlbumes() async {
        let viewModel = ArtistViewModel(artistID: SampleData.artist.id, catalog: SampleCatalogRepository())

        await viewModel.load()

        #expect(viewModel.state.value?.albums.count == SampleData.albums.filter { $0.artistID == SampleData.artist.id }.count)
    }

    @Test func inicioCargaAlbumesYArtistas() async {
        let viewModel = HomeViewModel(
            repository: StubTrackListRepository(pages: [nil: .success(firstPage)]),
            catalog: SampleCatalogRepository()
        )

        await viewModel.load()

        #expect(viewModel.albums == SampleData.albums)
        #expect(viewModel.artists == [SampleData.artist])
        #expect(viewModel.shelvesError == nil)
    }

    @Test func losCandadosDeInicioSalenDelBackend() async throws {
        let viewModel = HomeViewModel(
            repository: StubTrackListRepository(pages: [nil: .success(firstPage)]),
            catalog: SampleCatalogRepository()
        )

        await viewModel.load()

        let locked = try #require(viewModel.albums.first { $0.isLocked })
        let open = try #require(viewModel.albums.first { !$0.isLocked })
        #expect(locked.isLocked)
        #expect(!open.isLocked)
    }

    @Test func siFallaElCatalogoInicioConservaLasPistas() async {
        let viewModel = HomeViewModel(
            repository: StubTrackListRepository(pages: [nil: .success(firstPage)]),
            catalog: FailingCatalogRepository(error: .offline)
        )

        await viewModel.load()

        #expect(viewModel.state.value == firstPage.items)
        #expect(viewModel.shelvesError == .offline)
        #expect(viewModel.shelvesErrorMessage != nil)
        #expect(viewModel.albums.isEmpty)
    }

    @Test func artistaMuestraElErrorDelServidor() async {
        let viewModel = ArtistViewModel(artistID: "x", catalog: FailingCatalogRepository(error: .notFound))

        await viewModel.load()

        #expect(viewModel.state.hasFailed)
        #expect(viewModel.loadError == .notFound)
        #expect(viewModel.loadErrorMessage != nil)
    }

    @Test func albumMuestraElErrorDelServidor() async {
        let viewModel = AlbumDetailViewModel(
            albumID: "x",
            catalog: FailingCatalogRepository(error: .sessionExpired),
            library: SampleLibraryRepository()
        )

        await viewModel.load()

        #expect(viewModel.state.hasFailed)
        #expect(viewModel.loadError == .sessionExpired)
    }

    @Test func busquedaSinResultadosQuedaVacia() async {
        let viewModel = SearchViewModel(repository: SampleSearchRepository(isEmpty: true))
        viewModel.query = "nada"

        await viewModel.search()

        #expect(viewModel.state.value?.isEmpty == true)
        #expect(viewModel.searchedQuery == "nada")
    }

    @Test(arguments: SampleData.playlists)
    func cadaListaTieneLasCancionesQueAnuncia(playlist: Playlist) async {
        let viewModel = PlaylistDetailViewModel(playlistID: playlist.id, repository: SampleLibraryRepository())

        await viewModel.load()

        #expect(viewModel.state.value?.tracks.count == playlist.trackCount)
    }

    @Test func bibliotecaCargaSusTresSecciones() async {
        let viewModel = LibraryViewModel(repository: SampleLibraryRepository())

        await viewModel.load()

        #expect(viewModel.state.value?.playlists.count == 3)
        #expect(viewModel.state.value?.likedTracks.isEmpty == false)
        #expect(viewModel.state.value?.history.isEmpty == false)
    }

    @Test func reproductorReflejaLaPistaAbierta() throws {
        let playback = SamplePlaybackController()
        let viewModel = PlayerViewModel(playback: playback, library: SampleLibraryRepository())
        let track = try #require(SampleData.tracks.first)

        playback.play(track, isPreview: true)

        #expect(viewModel.nowPlaying?.track == track)
        #expect(viewModel.nowPlaying?.durationSeconds == 30)
    }

    @Test func muroDePagoCalculaElAhorroAnual() async {
        let viewModel = PaywallViewModel(billing: SampleBillingRepository())

        await viewModel.load()

        #expect(viewModel.annualSavingsPercent == 25)
    }

    @Test func compraDeAlbumPermiteCerrarLaHoja() async throws {
        let album = try #require(SampleData.albums.last)
        let viewModel = AlbumPurchaseViewModel(album: album, billing: SampleBillingRepository())

        let didBuy = await viewModel.buyAlbum()

        #expect(didBuy)
    }

    @Test func cuentaCargaElPerfil() async {
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: SampleBillingRepository())

        await viewModel.load()

        #expect(viewModel.state.value?.user.initials == "JS")
    }
}

private let firstPage = Page(items: Array(SampleData.tracks[0...1]), nextCursor: "dos")

/// Responde a cada cursor con la página o el fallo configurado.
private struct StubTrackListRepository: TrackListRepository {
    let pages: [String?: Result<Page<Track>, ContentError>]

    func tracks(cursor: String?) async throws -> Page<Track> {
        guard let result = pages[cursor] else { throw ContentError.notFound }
        return try result.get()
    }

    func track(id: String) async throws -> Track { throw ContentError.notFound }
}

private struct FailingCatalogRepository: CatalogRepository {
    let error: ContentError

    func artists(cursor: String?) async throws -> Page<Artist> { throw error }
    func artist(id: String) async throws -> Artist { throw error }
    func albums(cursor: String?) async throws -> Page<Album> { throw error }
    func albums(artistID: String, cursor: String?) async throws -> Page<Album> { throw error }
    func album(id: String) async throws -> Album { throw error }
    func tracks(albumID: String) async throws -> [Track] { throw error }
}

private struct FailingAuthRepository: AuthRepository {
    let error: AuthError

    func signIn(email: String, password: String) async throws { throw error }
    func register(email: String, password: String, displayName: String) async throws { throw error }
    func restoreSession() async -> Bool { false }
    func sessionExpirations() async -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func signOut() async throws {}
    func currentUser() async throws -> UserProfile { throw error }
}
