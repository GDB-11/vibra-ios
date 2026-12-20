import Domain
import Foundation
import Observation

/// Único reproductor de la app. Vive fuera de las vistas y de los ViewModels.
///
/// Si la pista está descargada usa el archivo local; si no, pide la URL a `StreamingRepository`.
/// Nunca registra URLs firmadas.
@Observable
@MainActor
public final class PlaybackService: PlaybackControlling {
    private static let previewDurationSeconds = 30
    /// Un salto mayor entre dos avances no es audio escuchado.
    private static let maxElapsedStep = 2.0
    /// Avances lejos del destino que se descartan tras un salto, por si son anteriores a él.
    private static let maxStaleElapsedEvents = 4
    /// Pasado este punto, «anterior» reinicia la pista en lugar de volver a la anterior.
    private static let restartThresholdSeconds = 3.0

    /// Hacia dónde se busca otra pista si la que se está cargando no se puede reproducir.
    private enum SkipDirection {
        case forward
        /// Si no queda ninguna reproducible hacia atrás, se vuelve a `origin`.
        case backward(origin: Int)
    }

    public private(set) var nowPlaying: NowPlaying?
    public private(set) var issue: PlaybackIssue?
    public private(set) var canSeek = false
    public private(set) var hasQueue = false

    @ObservationIgnored private let streaming: any StreamingRepository
    @ObservationIgnored private let engine: any AudioEngine
    @ObservationIgnored private let session: any AudioSessionControlling
    @ObservationIgnored private let publisher: any NowPlayingPublishing
    @ObservationIgnored private let remoteCommands: any RemoteCommandHandling
    @ObservationIgnored private let history: (any PlayHistoryRecording)?
    @ObservationIgnored private let downloads: (any LocalAudioProviding)?
    @ObservationIgnored private let background: (any BackgroundActivity)?

    @ObservationIgnored private var queue: [Track] = []
    @ObservationIgnored private var queueIndex = 0
    /// `false` con una canción suelta: sus bloqueos y fallos se publican en lugar de saltarse.
    @ObservationIgnored private var isQueue = false
    @ObservationIgnored private var skipDirection = SkipDirection.forward
    /// Último fallo saltado. Se avisa solo si la cola se queda sin pistas reproducibles.
    @ObservationIgnored private var lastSkippedFailure: PlaybackIssue?
    /// Posición exacta. `NowPlaying` la trunca a segundos, que no basta para el umbral de «anterior».
    @ObservationIgnored private var positionSeconds = 0.0

    /// Carga en curso. Es visible en el módulo para que las pruebas puedan esperarla.
    @ObservationIgnored private(set) var loadTask: Task<Void, Never>?
    /// Intención del usuario; se respeta aunque la URL todavía no haya llegado.
    @ObservationIgnored private var wantsToPlay = false
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var hasFailed = false
    @ObservationIgnored private var resumesAfterInterruption = false
    /// El último salto llegó al final. `AVPlayer` no avisa del final estando en pausa.
    @ObservationIgnored private var isAtEnd = false
    /// Salto que el motor todavía no ha confirmado con un avance cercano.
    @ObservationIgnored private var pendingSeek: (target: Double, remainingEvents: Int)?
    /// Segundos de audio escuchados y todavía sin registrar.
    @ObservationIgnored private var listenedSeconds = 0.0
    @ObservationIgnored private var lastPosition: Double?
    /// Último envío al historial. Es visible en el módulo para que las pruebas puedan esperarlo.
    @ObservationIgnored private(set) var historyTask: Task<Void, Never>?

    public convenience init(
        streaming: any StreamingRepository,
        history: (any PlayHistoryRecording)? = nil,
        downloads: (any LocalAudioProviding)? = nil
    ) {
        self.init(
            streaming: streaming,
            engine: AVPlayerAudioEngine(),
            session: SystemAudioSessionController(),
            publisher: SystemNowPlayingPublisher(),
            remoteCommands: SystemRemoteCommandController(),
            history: history,
            downloads: downloads,
            background: SystemBackgroundActivity()
        )
    }

    init(
        streaming: any StreamingRepository,
        engine: any AudioEngine,
        session: any AudioSessionControlling,
        publisher: any NowPlayingPublishing,
        remoteCommands: any RemoteCommandHandling,
        history: (any PlayHistoryRecording)? = nil,
        downloads: (any LocalAudioProviding)? = nil,
        background: (any BackgroundActivity)? = nil
    ) {
        self.streaming = streaming
        self.downloads = downloads
        self.background = background
        self.engine = engine
        self.session = session
        self.publisher = publisher
        self.remoteCommands = remoteCommands
        self.history = history

        engine.onEvent = { [weak self] in self?.handle($0) }
        session.onEvent = { [weak self] in self?.handle($0) }
        remoteCommands.onCommand = { [weak self] in self?.handle($0) }
    }

    // MARK: - Intenciones

    public func play(_ track: Track, isPreview: Bool) {
        replaceQueue(with: [track], isQueue: false)
        load(track, isPreview: isPreview, playing: true)
    }

    public func play(queue tracks: [Track]) {
        guard let first = tracks.first else { return }
        replaceQueue(with: tracks, isQueue: true)
        load(first, isPreview: false, playing: true)
    }

    private func replaceQueue(with tracks: [Track], isQueue: Bool) {
        queue = tracks
        queueIndex = 0
        self.isQueue = isQueue
        hasQueue = tracks.count > 1
        skipDirection = .forward
        lastSkippedFailure = nil
        resumesAfterInterruption = false
    }

    private var nextIndex: Int? {
        queueIndex + 1 < queue.count ? queueIndex + 1 : nil
    }

    private func move(to index: Int, direction: SkipDirection, playing: Bool) {
        queueIndex = index
        skipDirection = direction
        load(queue[index], isPreview: false, playing: playing)
    }

    /// Carga `track` sin tocar la cola.
    private func load(_ track: Track, isPreview: Bool, playing: Bool) {
        recordListening()
        loadTask?.cancel()
        engine.reset()
        resetSeekState()
        positionSeconds = 0
        isLoaded = false
        hasFailed = false
        wantsToPlay = playing
        issue = nil
        nowPlaying = NowPlaying(
            track: track,
            elapsedSeconds: 0,
            durationSeconds: isPreview ? Self.previewDurationSeconds : track.durationSeconds,
            isPlaying: playing,
            isPreview: isPreview
        )
        if isQueue, playing {
            background?.begin()
        }

        loadTask = Task { [weak self, streaming = self.streaming, downloads = self.downloads] in
            let local = await downloads?.localAudio(trackID: track.id) ?? .notDownloaded
            guard !Task.isCancelled else { return }

            let result: Result<StreamAccess, ContentError>
            switch local {
            case .available(let fileURL):
                result = .success(.granted(url: fileURL))
            case .locked:
                self?.giveUp(with: .downloadLocked(track: track))
                return
            case .notDownloaded:
                do {
                    result = .success(try await streaming.streamAccess(trackID: track.id))
                } catch {
                    result = .failure(error as? ContentError ?? .unexpected)
                }
            }
            // Otra pista o `stop()` dejan sin efecto una respuesta tardía.
            guard !Task.isCancelled else { return }
            self?.finishLoading(result, track: track, isPreview: isPreview)
        }
    }

    public func togglePlayPause() {
        if wantsToPlay {
            pause()
        } else {
            resume()
        }
    }

    public func skipToNext() {
        guard nowPlaying != nil, let next = nextIndex else { return }
        move(to: next, direction: .forward, playing: wantsToPlay)
    }

    public func skipToPrevious() {
        guard nowPlaying != nil else { return }
        guard queueIndex > 0, positionSeconds <= Self.restartThresholdSeconds else {
            seek(to: 0)
            return
        }
        move(to: queueIndex - 1, direction: .backward(origin: queueIndex), playing: wantsToPlay)
    }

    public func clearIssue() {
        issue = nil
    }

    public func waitUntilLoaded() async {
        // Saltar una pista de la cola encadena otra carga.
        while let task = loadTask {
            await task.value
            if task == loadTask { return }
        }
    }

    public func stop() {
        recordListening()
        issue = nil
        loadTask?.cancel()
        loadTask = nil
        wantsToPlay = false
        isLoaded = false
        hasFailed = false
        resumesAfterInterruption = false
        resetSeekState()
        replaceQueue(with: [], isQueue: false)
        positionSeconds = 0
        background?.end()
        engine.reset()
        nowPlaying = nil
        publisher.clear()
        remoteCommands.disable()
        session.deactivate()
    }

    // MARK: - Carga y estado

    private func finishLoading(_ result: Result<StreamAccess, ContentError>, track: Track, isPreview: Bool) {
        let url: URL
        let playsPreview: Bool

        switch result {
        case .success(.granted(let fullURL)):
            // Si ya hay derechos, se reproduce la pista completa aunque se pidiera la vista previa.
            url = fullURL
            playsPreview = false
        case .success(.locked(let previewURL)):
            guard isPreview, let previewURL else {
                giveUp(with: .locked(track: track, hasPreview: previewURL != nil))
                return
            }
            url = previewURL
            playsPreview = true
        case .failure(let reason):
            giveUp(with: .failed(track: track, reason: reason))
            return
        }

        if playsPreview != isPreview {
            nowPlaying = NowPlaying(
                track: track,
                elapsedSeconds: 0,
                durationSeconds: track.durationSeconds,
                isPlaying: wantsToPlay,
                isPreview: playsPreview
            )
        }

        do {
            try session.activate()
        } catch {
            abandon(with: .failed(track: track, reason: .unexpected))
            return
        }

        engine.load(url)
        isLoaded = true
        remoteCommands.enable(skipping: hasQueue)
        if wantsToPlay {
            engine.play()
        }
        lastSkippedFailure = nil
        background?.end()
        publish()
    }

    /// La pista no se puede reproducir. Una canción suelta se abandona; en una cola se pasa a otra,
    /// sin pasar por `stop()` para que el widget y la Live Activity no se vacíen.
    private func giveUp(with newIssue: PlaybackIssue) {
        guard isQueue else {
            abandon(with: newIssue)
            return
        }
        if case .failed(_, let reason) = newIssue {
            // No son fallos de esta pista: saltar pediría la cola entera al backend.
            if reason == .sessionExpired || reason == .tooManyRequests {
                abandon(with: newIssue)
                return
            }
            lastSkippedFailure = newIssue
        }

        switch skipDirection {
        case .backward(let origin):
            if queueIndex > 0 {
                move(to: queueIndex - 1, direction: skipDirection, playing: wantsToPlay)
            } else {
                move(to: origin, direction: .forward, playing: wantsToPlay)
            }
        case .forward:
            if let next = nextIndex {
                move(to: next, direction: .forward, playing: wantsToPlay)
            } else {
                let failure = lastSkippedFailure
                stop()
                issue = failure
            }
        }
    }

    /// Deja de reproducir y publica el motivo.
    private func abandon(with newIssue: PlaybackIssue) {
        stop()
        issue = newIssue
    }

    private func pause() {
        guard nowPlaying != nil else { return }
        wantsToPlay = false
        resumesAfterInterruption = false
        engine.pause()
        update(isPlaying: false)
        publish()
    }

    private func resume() {
        guard let current = nowPlaying else { return }

        // Un elemento fallido no se puede reanudar: se vuelve a pedir la URL desde el principio.
        if hasFailed {
            resumesAfterInterruption = false
            load(current.track, isPreview: current.isPreview, playing: true)
            return
        }

        // Se saltó al final estando en pausa: toca la siguiente.
        if isAtEnd, let next = nextIndex {
            resumesAfterInterruption = false
            move(to: next, direction: .forward, playing: true)
            return
        }

        if isLoaded {
            do {
                // Tras una interrupción hay que activar la sesión otra vez.
                try session.activate()
            } catch {
                issue = .failed(track: current.track, reason: .unexpected)
                return
            }
        }

        wantsToPlay = true
        resumesAfterInterruption = false
        issue = nil

        if current.isFinished || isAtEnd {
            isAtEnd = false
            pendingSeek = nil
            engine.seek(to: 0)
            positionSeconds = 0
            update(elapsedSeconds: 0, isFinished: false)
        }
        if isLoaded {
            engine.play()
        }
        update(isPlaying: true)
        publish()
    }

    public func seek(to seconds: Double) {
        guard isLoaded, let current = nowPlaying, seconds.isFinite else { return }
        let target = min(max(seconds, 0), Double(current.durationSeconds))
        engine.seek(to: target)
        isAtEnd = target >= Double(current.durationSeconds)
        pendingSeek = (target, Self.maxStaleElapsedEvents)
        lastPosition = nil
        positionSeconds = target
        update(elapsedSeconds: Int(target), isFinished: false)
        publish()
    }

    private func resetSeekState() {
        canSeek = false
        isAtEnd = false
        pendingSeek = nil
    }

    /// Tras un salto, el motor puede informar todavía de la posición anterior.
    private func isStale(_ seconds: Double) -> Bool {
        guard let pending = pendingSeek else { return false }
        if abs(seconds - pending.target) <= Self.maxElapsedStep || pending.remainingEvents == 0 {
            pendingSeek = nil
            return false
        }
        pendingSeek = (pending.target, pending.remainingEvents - 1)
        return true
    }

    // MARK: - Eventos

    private func handle(_ event: AudioEngineEvent) {
        guard isLoaded, let current = nowPlaying else { return }

        switch event {
        case .elapsed(let seconds):
            guard seconds.isFinite else { return }
            // El motor solo informa de la posición cuando el elemento está listo.
            if !canSeek { canSeek = true }
            guard !isStale(seconds) else { return }
            countListening(at: seconds)
            positionSeconds = max(seconds, 0)
            update(elapsedSeconds: min(max(Int(seconds), 0), current.durationSeconds))
        case .duration(let seconds):
            guard seconds.isFinite, seconds > 0 else { return }
            let rounded = Int(seconds.rounded())
            let duration = current.isPreview ? min(rounded, Self.previewDurationSeconds) : rounded
            guard duration != current.durationSeconds else { return }
            update(durationSeconds: duration)
            publish()
        case .finished:
            // Sin marcarla como terminada: fuera de la app eso vacía el widget y la Live Activity.
            if let next = nextIndex {
                move(to: next, direction: .forward, playing: wantsToPlay)
                return
            }
            wantsToPlay = false
            pendingSeek = nil
            engine.pause()
            update(elapsedSeconds: current.durationSeconds, isPlaying: false, isFinished: true)
            publish()
            recordListening()
        case .failed:
            if isQueue {
                skipDirection = .forward
                giveUp(with: .failed(track: current.track, reason: .unexpected))
                return
            }
            wantsToPlay = false
            isLoaded = false
            hasFailed = true
            resumesAfterInterruption = false
            resetSeekState()
            engine.reset()
            update(isPlaying: false)
            publish()
            issue = .failed(track: current.track, reason: .unexpected)
        }
    }

    private func handle(_ event: AudioSessionEvent) {
        guard nowPlaying != nil else { return }

        switch event {
        case .interruptionBegan:
            let shouldRemember = wantsToPlay || resumesAfterInterruption
            pause()
            resumesAfterInterruption = shouldRemember
        case .interruptionEnded(let shouldResume):
            let wasPlaying = resumesAfterInterruption
            resumesAfterInterruption = false
            if shouldResume, wasPlaying {
                resume()
            }
        case .outputDeviceRemoved:
            // Nunca se reanuda solo: el audio no debe salir de golpe por el altavoz.
            pause()
        }
    }

    private func handle(_ command: RemoteCommand) {
        switch command {
        case .play: resume()
        case .pause: pause()
        case .togglePlayPause: togglePlayPause()
        case .seek(let seconds): seek(to: seconds)
        case .next: skipToNext()
        case .previous: skipToPrevious()
        }
    }

    // MARK: - Historial

    private func countListening(at position: Double) {
        if wantsToPlay, let lastPosition {
            let step = position - lastPosition
            if step > 0, step <= Self.maxElapsedStep {
                listenedSeconds += step
            }
        }
        lastPosition = position
    }

    /// Envía lo escuchado de la pista actual al terminar, al cambiar de pista o al detenerla.
    /// Las vistas previas y menos de un segundo no cuentan. Un fallo no interrumpe la reproducción.
    private func recordListening() {
        let seconds = listenedSeconds
        listenedSeconds = 0
        lastPosition = nil
        guard let history, let current = nowPlaying, !current.isPreview, seconds >= 1 else { return }
        let trackID = current.track.id
        let playedMs = Int(seconds * 1000)
        historyTask = Task {
            try? await history.recordPlay(trackID: trackID, playedMs: playedMs)
        }
    }

    // MARK: - Publicación

    /// Solo asigna si algo cambia, para no invalidar las vistas sin motivo.
    private func update(
        elapsedSeconds: Int? = nil,
        durationSeconds: Int? = nil,
        isPlaying: Bool? = nil,
        isFinished: Bool? = nil
    ) {
        guard let current = nowPlaying else { return }
        let updated = NowPlaying(
            track: current.track,
            elapsedSeconds: elapsedSeconds ?? current.elapsedSeconds,
            durationSeconds: durationSeconds ?? current.durationSeconds,
            isPlaying: isPlaying ?? current.isPlaying,
            isPreview: current.isPreview,
            isFinished: isFinished ?? current.isFinished
        )
        if updated != current {
            nowPlaying = updated
        }
    }

    private func publish() {
        // Antes de tener audio no se muestra nada en la pantalla de bloqueo.
        guard let nowPlaying, isLoaded || hasFailed else { return }
        publisher.publish(nowPlaying)
    }
}
