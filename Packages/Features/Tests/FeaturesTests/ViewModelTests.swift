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

    @Test func soloLosFallosDeReproduccionTienenAviso() throws {
        let track = try #require(SampleData.tracks.first)
        let playback = SamplePlaybackController(issue: .failed(track: track, reason: .notFound))
        let viewModel = PlayerViewModel(playback: playback, likes: LikesStore(repository: SampleLibraryRepository()))

        #expect(PlayerViewModel.failureMessage(for: viewModel.issue) != nil)
        #expect(PlayerViewModel.failureMessage(for: .locked(track: track, hasPreview: true)) == nil)
        #expect(PlayerViewModel.failureMessage(for: .downloadLocked(track: track)) != nil)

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
            catalog: SampleCatalogRepository()
        )

        await viewModel.load()

        #expect(viewModel.state.hasFailed)
    }

    @Test func artistaCargaSusAlbumes() async {
        let viewModel = ArtistViewModel(artistID: SampleData.artist.id, catalog: SampleCatalogRepository())

        await viewModel.load()

        #expect(viewModel.state.value?.albums.count == SampleData.albums.filter { $0.artistID == SampleData.artist.id }.count)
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
            catalog: FailingCatalogRepository(error: .sessionExpired)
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

        #expect(viewModel.entries.state.value?.count == playlist.trackCount)
    }

    @Test func bibliotecaCargaSusTresSecciones() async {
        let viewModel = LibraryViewModel(
            repository: SampleLibraryRepository(),
            billing: SampleBillingRepository(),
            catalog: SampleCatalogRepository(),
            tracks: SampleTrackListRepository()
        )

        await viewModel.load()

        #expect(viewModel.playlists.state.value?.count == 3)
        #expect(viewModel.likedTracks.state.value?.isEmpty == false)
        #expect(viewModel.history.state.value?.isEmpty == false)
    }

    @Test func reproductorReflejaLaPistaAbierta() throws {
        let playback = SamplePlaybackController()
        let viewModel = PlayerViewModel(playback: playback, likes: LikesStore(repository: SampleLibraryRepository()))
        let track = try #require(SampleData.tracks.first)

        playback.play(track, isPreview: true)

        #expect(viewModel.nowPlaying?.track == track)
        #expect(viewModel.nowPlaying?.durationSeconds == 30)
    }

    private func makeSeekablePlayer(
        canSeek: Bool = true,
        isPreview: Bool = false
    ) throws -> (SamplePlaybackController, PlayerViewModel) {
        let track = try #require(SampleData.tracks.first)
        let playback = SamplePlaybackController(
            nowPlaying: SamplePlaybackController.sample(track, isPreview: isPreview),
            canSeek: canSeek
        )
        return (playback, PlayerViewModel(playback: playback, likes: LikesStore(repository: SampleLibraryRepository())))
    }

    @Test func alArrastrarSeMuestraElDedoSinMoverElAudio() throws {
        let (playback, viewModel) = try makeSeekablePlayer(isPreview: true)

        viewModel.scrub(toFraction: 0.5)

        #expect(viewModel.displayedNowPlaying?.elapsedSeconds == 15)
        #expect(playback.nowPlaying?.elapsedSeconds == 8)
    }

    @Test func alSoltarSeSalta() throws {
        let (playback, viewModel) = try makeSeekablePlayer(isPreview: true)

        viewModel.scrub(toFraction: 0.5)
        viewModel.endScrub()

        #expect(playback.nowPlaying?.elapsedSeconds == 15)
        #expect(viewModel.displayedNowPlaying == playback.nowPlaying)
    }

    @Test func unArrastreCanceladoNoSalta() throws {
        let (playback, viewModel) = try makeSeekablePlayer(isPreview: true)

        viewModel.scrub(toFraction: 0.5)
        viewModel.cancelScrub()
        viewModel.endScrub()

        #expect(playback.nowPlaying?.elapsedSeconds == 8)
    }

    @Test(arguments: [(-1.0, 0), (2.0, 30)])
    func elArrastreNoSaleDeLaVistaPrevia(fraction: Double, expected: Int) throws {
        let (playback, viewModel) = try makeSeekablePlayer(isPreview: true)

        viewModel.scrub(toFraction: fraction)
        viewModel.endScrub()

        #expect(playback.nowPlaying?.elapsedSeconds == expected)
    }

    @Test func mientrasCargaNoSePuedeSaltar() throws {
        let (playback, viewModel) = try makeSeekablePlayer(canSeek: false, isPreview: true)

        viewModel.scrub(toFraction: 0.5)
        viewModel.endScrub()
        viewModel.seekForward()

        #expect(!viewModel.canSeek)
        #expect(playback.nowPlaying?.elapsedSeconds == 8)
    }

    @Test func siCambiaLaPistaDuranteElArrastreNoSeSalta() throws {
        let (playback, viewModel) = try makeSeekablePlayer()
        let other = try #require(SampleData.tracks.first { $0.id != playback.nowPlaying?.track.id })

        viewModel.scrub(toFraction: 0.9)
        playback.play(other, isPreview: true)
        viewModel.endScrub()

        #expect(playback.nowPlaying?.elapsedSeconds == 8)
    }

    @Test func voiceOverAjustaDeDiezEnDiezSegundos() throws {
        let (playback, viewModel) = try makeSeekablePlayer(isPreview: true)

        viewModel.seekForward()
        #expect(playback.nowPlaying?.elapsedSeconds == 18)
        viewModel.seekBackward()
        viewModel.seekBackward()
        #expect(playback.nowPlaying?.elapsedSeconds == 0)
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

private struct FailingCatalogRepository: CatalogRepository {
    let error: ContentError

    func featuredArtists(cursor: String?) async throws -> Page<Artist> { throw error }
    func artist(id: String) async throws -> Artist { throw error }
    func newReleases(cursor: String?) async throws -> Page<Album> { throw error }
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

// MARK: - Reproducir y Aleatorio de un álbum

/// Catálogo con un solo álbum, con las pistas y los candados que se le digan.
private struct AlbumQueueCatalog: CatalogRepository {
    let albumTracks: [Track]

    func featuredArtists(cursor: String?) async throws -> Page<Artist> { Page(items: []) }
    func artist(id: String) async throws -> Artist { throw ContentError.notFound }
    func newReleases(cursor: String?) async throws -> Page<Album> { Page(items: []) }
    func albums(artistID: String, cursor: String?) async throws -> Page<Album> { Page(items: []) }
    func album(id: String) async throws -> Album { SampleData.albums[0] }
    func tracks(albumID: String) async throws -> [Track] { albumTracks }
}

@MainActor
struct AlbumQueueTests {
    private func viewModel(locked: [Bool]) async -> AlbumDetailViewModel {
        let tracks = locked.enumerated().map { index, isLocked in
            Track(
                id: "t\(index)", title: "Pista \(index)", albumID: "album", albumTitle: "Álbum",
                artistName: "Artista", number: index + 1, durationSeconds: 180,
                price: Money(cents: 100, currencyCode: "PEN"), storeProductID: nil,
                isLocked: isLocked, artworkHue: 0
            )
        }
        let viewModel = AlbumDetailViewModel(
            albumID: "album",
            catalog: AlbumQueueCatalog(albumTracks: tracks),
            shuffle: { $0.reversed() }
        )
        await viewModel.load()
        return viewModel
    }

    @Test func conSuscripcionOElAlbumCompradoSuenaEntero() async {
        let viewModel = await viewModel(locked: [false, false, false])

        #expect(viewModel.canPlay)
        #expect(viewModel.queue(shuffled: false).map(\.id) == ["t0", "t1", "t2"])
        #expect(viewModel.queue(shuffled: true).map(\.id) == ["t2", "t1", "t0"])
    }

    @Test func conAlgunasPistasCompradasSoloSuenanEsas() async {
        let viewModel = await viewModel(locked: [false, true, false])

        #expect(viewModel.queue(shuffled: false).map(\.id) == ["t0", "t2"])
        #expect(viewModel.queue(shuffled: true).map(\.id) == ["t2", "t0"])
    }

    @Test func sinNingunaPistaAccesibleNoHayBotones() async {
        let viewModel = await viewModel(locked: [true, true, true])

        #expect(!viewModel.canPlay)
    }
}
