import AppIntents
import Domain
import Playback

// `AudioPlaybackIntent` permite al sistema iniciar el audio sin abrir la app.
// Sin `nonisolated` explícito: no se admite con `@Parameter` ni `@Dependency`, y sus protocolos,
// que son `Sendable`, ya dejan estos tipos fuera del actor principal.

struct PlayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Reproducir"
    static let description = IntentDescription("Reanuda la canción abierta en Vibra.")

    @Dependency private var environment: AppEnvironment

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await environment.requireSession()
        let outcome = await PlaybackCommands(playback: environment.playback).resume()
        await PlaybackSurfaces.sync(with: environment.playback.nowPlaying)
        return .result(dialog: try outcome.dialog())
    }
}

struct PauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pausar"
    static let description = IntentDescription("Pausa la canción que suena en Vibra.")

    @Dependency private var environment: AppEnvironment

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = PlaybackCommands(playback: environment.playback).pause()
        await PlaybackSurfaces.sync(with: environment.playback.nowPlaying)
        return .result(dialog: try outcome.dialog())
    }
}

struct PlayTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Reproducir canción"
    static let description = IntentDescription("Reproduce una canción de Vibra.")

    static var parameterSummary: some ParameterSummary {
        Summary("Reproducir \(\.$track)")
    }

    @Parameter(title: "Canción")
    var track: TrackEntity

    @Dependency private var environment: AppEnvironment

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await environment.requireSession()
        let selected = try await environment.track(for: track)
        let outcome = await PlaybackCommands(playback: environment.playback).play(selected)
        await PlaybackSurfaces.sync(with: environment.playback.nowPlaying)
        return .result(dialog: try outcome.dialog())
    }
}

/// Al tocar una canción en Spotlight: abre la app y hace lo mismo que tocarla en una lista.
struct OpenTrackIntent: OpenIntent {
    static let title: LocalizedStringResource = "Abrir canción"

    @Parameter(title: "Canción")
    var target: TrackEntity

    @Dependency private var environment: AppEnvironment

    @MainActor
    func perform() async throws -> some IntentResult {
        try await environment.requireSession()
        environment.playback.play(try await environment.track(for: target), isPreview: false)
        return .result()
    }
}

/// Fallos que Siri y Atajos leen al usuario.
nonisolated enum PlaybackIntentError: Error, CustomLocalizedStringResourceConvertible {
    case signedOut
    case offline
    case notFound
    case tooManyRequests
    case unexpected

    init(_ error: ContentError) {
        switch error {
        case .offline: self = .offline
        case .sessionExpired: self = .signedOut
        case .notFound: self = .notFound
        case .tooManyRequests: self = .tooManyRequests
        case .unexpected: self = .unexpected
        }
    }

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .signedOut: "Abre Vibra e inicia sesión."
        case .offline: "No hay conexión a internet."
        case .notFound: "Esa canción no está disponible."
        case .tooManyRequests: "Hay demasiadas solicitudes. Espera un momento."
        case .unexpected: "No se pudo reproducir. Inténtalo de nuevo."
        }
    }
}

private extension AppEnvironment {
    func requireSession() async throws {
        guard await auth.restoreSession() else { throw PlaybackIntentError.signedOut }
    }

    func track(for entity: TrackEntity) async throws -> Track {
        do {
            return try await tracks.track(id: entity.id)
        } catch let error as ContentError {
            throw PlaybackIntentError(error)
        }
    }
}

private extension PlaybackCommands.Outcome {
    func dialog() throws -> IntentDialog {
        switch self {
        case .playing(let track): "Suena \(track.title)."
        case .preview(let track): "No tienes acceso a \(track.title). Suena la vista previa de 30 segundos."
        case .locked(let track): "No tienes acceso a \(track.title) y no tiene vista previa."
        case .paused: "En pausa."
        case .nothingToPlay: "No hay ninguna canción abierta en Vibra. Pide reproducir una canción."
        case .superseded: "Se pidió otra canción."
        case .failed(let reason): throw PlaybackIntentError(reason)
        }
    }
}
