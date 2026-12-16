import AppIntents
import Foundation
import os

/// Reproduce o pausa la canción abierta, desde los botones del widget y la Live Activity.
///
/// La extensión solo lo usa para dibujar el botón: `AudioPlaybackIntent` y `LiveActivityIntent`
/// hacen que `perform()` se ejecute en el proceso de la app, que es donde está el reproductor.
///
/// Se compila en la app y en la extensión (carpeta `VibraShared`, en los dos targets), y no en un
/// paquete local: cada target tiene que incluir el intent en sus propios metadatos de App Intents.
struct SetPlaybackIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Reproducir o pausar"
    static let isDiscoverable = false

    /// El estado que pide el botón.
    @Parameter(title: "Reproducir")
    var playing: Bool

    @Dependency private var handler: PlaybackSurfaceHandler

    init() {}

    init(playing: Bool) {
        self.playing = playing
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // Antes de leer `handler`: si falta la dependencia, queda constancia de que se llegó aquí.
        let process = Bundle.main.bundleIdentifier ?? "?"
        Logger(subsystem: "vibra.Vibra", category: "PlaybackButton")
            .notice("perform playing=\(playing, privacy: .public) process=\(process, privacy: .public)")
        await handler.setPlaying(playing)
        return .result()
    }
}

/// Lo que hace la app al pulsar el botón. La app lo registra en `AppDependencyManager` al arrancar;
/// así la extensión, que también compila este archivo, no depende del reproductor.
@MainActor
final class PlaybackSurfaceHandler {
    private let action: @MainActor (Bool) async -> Void

    init(action: @escaping @MainActor (Bool) async -> Void) {
        self.action = action
    }

    func setPlaying(_ playing: Bool) async {
        await action(playing)
    }
}
