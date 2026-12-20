import Domain
import Foundation
import Testing

@testable import Playback

@MainActor
struct PlaybackQueueTests {
    private let engine = FakeAudioEngine()
    private let session = FakeAudioSession()
    private let publisher = FakeNowPlayingPublisher()
    private let remoteCommands = FakeRemoteCommands()
    private let background = FakeBackgroundActivity()
    private let tracks = (1...4).map { number in
        Track(
            id: "t\(number)", title: "Pista \(number)", albumID: "album", albumTitle: "Álbum",
            artistName: "Artista", number: number, durationSeconds: 180,
            price: Money(cents: 100, currencyCode: "PEN"), storeProductID: nil,
            isLocked: false, artworkHue: 0
        )
    }

    private func makeService(
        _ responses: [String: QueueStreaming.Response] = [:],
        history: FakeHistory? = nil
    ) -> PlaybackService {
        PlaybackService(
            streaming: QueueStreaming(responses),
            engine: engine,
            session: session,
            publisher: publisher,
            remoteCommands: remoteCommands,
            history: history,
            background: background
        )
    }

    private func urls(_ indices: [Int]) -> [URL] {
        indices.map { QueueStreaming.url(for: tracks[$0]) }
    }

    private func playingQueue(_ responses: [String: QueueStreaming.Response] = [:]) async -> PlaybackService {
        let service = makeService(responses)
        service.play(queue: tracks)
        await service.waitUntilLoaded()
        return service
    }

    // MARK: - Avance automático

    @Test func alTerminarSuenaLaSiguiente() async {
        let service = await playingQueue()

        engine.onEvent?(.finished)
        await service.waitUntilLoaded()

        #expect(engine.loadedURLs == urls([0, 1]))
        #expect(service.nowPlaying?.track == tracks[1])
        #expect(engine.isPlaying)
    }

    @Test func entreDosPistasNoSeVacianElWidgetNiLaLiveActivity() async {
        let service = await playingQueue()

        engine.onEvent?(.finished)

        // Antes de que llegue la URL: hay pista y no está terminada.
        #expect(service.nowPlaying?.track == tracks[1])
        #expect(service.nowPlaying?.isFinished == false)
        #expect(service.nowPlaying?.isPlaying == true)
        #expect(!publisher.isCleared)
        #expect(!publisher.published.contains { $0.isFinished })
        #expect(session.deactivations == 0)
        await service.waitUntilLoaded()
    }

    @Test func mientrasSePreparaLaSiguienteSePideTiempoEnSegundoPlano() async {
        let service = await playingQueue()
        #expect(!background.isActive)

        engine.onEvent?(.finished)
        #expect(background.isActive)
        await service.waitUntilLoaded()

        #expect(!background.isActive)
    }

    @Test func alCambiarDePistaSeRegistraLoEscuchado() async {
        let history = FakeHistory()
        let service = makeService(history: history)
        service.play(queue: tracks)
        await service.waitUntilLoaded()

        engine.onEvent?(.elapsed(seconds: 0))
        engine.onEvent?(.elapsed(seconds: 1.5))
        engine.onEvent?(.finished)
        await service.historyTask?.value
        await service.waitUntilLoaded()

        #expect(await history.plays == [FakeHistory.Play(trackID: "t1", playedMs: 1500)])
    }

    @Test func alTerminarLaUltimaSeDetiene() async {
        let service = await playingQueue()
        for _ in 1..<tracks.count {
            engine.onEvent?(.finished)
            await service.waitUntilLoaded()
        }

        engine.onEvent?(.finished)

        #expect(engine.loadedURLs == urls([0, 1, 2, 3]))
        #expect(!engine.isPlaying)
        #expect(service.nowPlaying?.track == tracks[3])
        #expect(service.nowPlaying?.isFinished == true)
    }

    @Test func reproducirTrasSaltarAlFinalEnPausaPasaALaSiguiente() async {
        let service = await playingQueue()
        service.togglePlayPause()

        service.seek(to: 180)
        service.togglePlayPause()
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[1])
        #expect(engine.isPlaying)
    }

    // MARK: - Siguiente y anterior

    @Test func conColaSeOfrecenAnteriorYSiguiente() async {
        let service = await playingQueue()

        #expect(service.hasQueue)
        #expect(remoteCommands.isSkippingEnabled)
    }

    @Test(arguments: [false, true]) func sinColaNoSeOfrecenAnteriorNiSiguiente(comoColaDeUna: Bool) async {
        let service = await playingQueue()

        if comoColaDeUna {
            service.play(queue: [tracks[0]])
        } else {
            service.play(tracks[0], isPreview: false)
        }
        await service.waitUntilLoaded()

        #expect(!service.hasQueue)
        #expect(remoteCommands.isEnabled)
        #expect(!remoteCommands.isSkippingEnabled)
    }

    @Test func siguientePasaALaSiguiente() async {
        let service = await playingQueue()

        service.skipToNext()
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[1])
    }

    @Test func siguienteEnPausaNoEmpiezaASonar() async {
        let service = await playingQueue()
        service.togglePlayPause()

        service.skipToNext()
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[1])
        #expect(service.nowPlaying?.isPlaying == false)
        #expect(!engine.isPlaying)
    }

    @Test func siguienteEnLaUltimaNoHaceNada() async {
        let service = makeService()
        service.play(queue: [tracks[0]])
        await service.waitUntilLoaded()

        service.skipToNext()

        #expect(engine.loadedURLs == urls([0]))
        #expect(engine.isPlaying)
    }

    @Test(arguments: [3.1, 3.9, 10.0])
    func anteriorDespuesDeTresSegundosReinicia(position: Double) async {
        let service = await playingQueue()
        service.skipToNext()
        await service.waitUntilLoaded()
        engine.onEvent?(.elapsed(seconds: position))

        service.skipToPrevious()

        #expect(engine.seeks == [0])
        #expect(service.nowPlaying?.track == tracks[1])
    }

    @Test(arguments: [0.0, 2.0, 3.0])
    func anteriorAntesDeTresSegundosVuelveALaAnterior(position: Double) async {
        let service = await playingQueue()
        service.skipToNext()
        await service.waitUntilLoaded()
        engine.onEvent?(.elapsed(seconds: position))

        service.skipToPrevious()
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[0])
        #expect(engine.seeks.isEmpty)
    }

    @Test func anteriorEnLaPrimeraLaReinicia() async {
        let service = await playingQueue()

        service.skipToPrevious()

        #expect(engine.seeks == [0])
        #expect(service.nowPlaying?.track == tracks[0])
    }

    // MARK: - Pistas que no se pueden reproducir

    @Test func unaPistaBloqueadaSeSaltaSinPublicarElBloqueo() async {
        let service = await playingQueue(["t2": .locked])

        engine.onEvent?(.finished)
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[2])
        #expect(service.nowPlaying?.isPreview == false)
        #expect(service.issue == nil)
        #expect(engine.loadedURLs == urls([0, 2]))
    }

    @Test(arguments: [ContentError.offline, .notFound, .unexpected])
    func unaPistaConErrorSeSalta(error: ContentError) async {
        let service = await playingQueue(["t1": .failure(error)])

        #expect(service.nowPlaying?.track == tracks[1])
        #expect(service.issue == nil)
    }

    @Test func unFalloAMitadDeLaPistaPasaALaSiguiente() async {
        let service = await playingQueue()

        engine.onEvent?(.failed)
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[1])
        #expect(engine.isPlaying)
        #expect(service.issue == nil)
    }

    @Test func unaDescargaBloqueadaSeSaltaSinAviso() async {
        let service = PlaybackService(
            streaming: QueueStreaming(),
            engine: engine,
            session: session,
            publisher: publisher,
            remoteCommands: remoteCommands,
            downloads: FakeDownloads(audio: .locked)
        )

        service.play(queue: tracks)
        await service.waitUntilLoaded()

        #expect(engine.loadedURLs.isEmpty)
        #expect(service.nowPlaying == nil)
        #expect(service.issue == nil)
    }

    @Test func anteriorSaltaLasBloqueadasHaciaAtras() async {
        let service = await playingQueue(["t2": .locked])
        service.skipToNext()
        await service.waitUntilLoaded()
        #expect(service.nowPlaying?.track == tracks[2])

        service.skipToPrevious()
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[0])
    }

    @Test func sinNingunaReproducibleDetrasAnteriorVuelveALaQueSonaba() async {
        let service = await playingQueue(["t1": .locked])
        #expect(service.nowPlaying?.track == tracks[1])

        service.skipToPrevious()
        await service.waitUntilLoaded()

        #expect(service.nowPlaying?.track == tracks[1])
        #expect(service.issue == nil)
    }

    @Test func siTodasEstanBloqueadasSeDetieneSinAviso() async {
        let service = await playingQueue(["t1": .locked, "t2": .locked, "t3": .locked, "t4": .locked])

        #expect(service.nowPlaying == nil)
        #expect(service.issue == nil)
        #expect(!background.isActive)
    }

    @Test func siNingunaSePuedeReproducirPorFallosSeAvisa() async {
        let service = await playingQueue([
            "t1": .failure(.offline), "t2": .locked, "t3": .failure(.notFound), "t4": .locked
        ])

        #expect(service.nowPlaying == nil)
        #expect(service.issue == .failed(track: tracks[2], reason: .notFound))
    }

    @Test(arguments: [ContentError.sessionExpired, .tooManyRequests])
    func losFallosQueNoSonDeLaPistaDetienenLaCola(error: ContentError) async {
        let service = await playingQueue(["t1": .failure(error)])

        #expect(service.nowPlaying == nil)
        #expect(engine.loadedURLs.isEmpty)
        #expect(service.issue == .failed(track: tracks[0], reason: error))
    }

    // MARK: - Reemplazo

    @Test func elegirUnaCancionSueltaReemplazaLaCola() async {
        let service = await playingQueue()

        service.play(tracks[3], isPreview: false)
        await service.waitUntilLoaded()
        engine.onEvent?(.finished)

        #expect(engine.loadedURLs == urls([0, 3]))
        #expect(service.nowPlaying?.isFinished == true)
    }

    @Test func unaCancionSueltaBloqueadaSiguePublicandoElBloqueo() async {
        let service = await playingQueue(["t4": .locked])

        service.play(tracks[3], isPreview: false)
        await service.waitUntilLoaded()

        #expect(service.issue == .locked(track: tracks[3], hasPreview: true))
    }

    @Test func otraColaReemplazaLaAnterior() async {
        let service = await playingQueue()

        service.play(queue: [tracks[2], tracks[0]])
        await service.waitUntilLoaded()
        engine.onEvent?(.finished)
        await service.waitUntilLoaded()

        #expect(engine.loadedURLs == urls([0, 2, 0]))
    }

    @Test func unaColaVaciaNoCambiaNada() async {
        let service = await playingQueue()

        service.play(queue: [])

        #expect(service.nowPlaying?.track == tracks[0])
        #expect(engine.isPlaying)
    }

    @Test func detenerVaciaLaCola() async {
        let service = await playingQueue()

        service.stop()
        service.skipToNext()

        #expect(service.nowPlaying == nil)
    }

    // MARK: - Controles del sistema

    @Test func siguienteYAnteriorFuncionanDesdeLosControlesDelSistema() async {
        let service = await playingQueue()

        remoteCommands.onCommand?(.next)
        await service.waitUntilLoaded()
        #expect(service.nowPlaying?.track == tracks[1])

        remoteCommands.onCommand?(.previous)
        await service.waitUntilLoaded()
        #expect(service.nowPlaying?.track == tracks[0])
    }
}
