import AppIntents

/// Reproduce o pausa la canción abierta, desde los botones del widget y la Live Activity.
///
/// La extensión solo lo usa para dibujar el botón: `AudioPlaybackIntent` y `LiveActivityIntent`
/// hacen que `perform()` se ejecute en el proceso de la app, que es donde está el reproductor.
public struct SetPlaybackIntent: AudioPlaybackIntent, LiveActivityIntent {
    public static let title: LocalizedStringResource = "Reproducir o pausar"
    public static let isDiscoverable = false

    /// El estado que pide el botón.
    @Parameter(title: "Reproducir")
    public var playing: Bool

    @Dependency private var handler: PlaybackSurfaceHandler

    public init() {}

    public init(playing: Bool) {
        self.playing = playing
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await handler.setPlaying(playing)
        return .result()
    }
}

/// Lo que hace la app al pulsar el botón. La app lo registra en `AppDependencyManager` al arrancar;
/// así este paquete, que también enlaza la extensión, no depende del reproductor.
@MainActor
public final class PlaybackSurfaceHandler {
    private let action: @MainActor (Bool) async -> Void

    public init(action: @escaping @MainActor (Bool) async -> Void) {
        self.action = action
    }

    func setPlaying(_ playing: Bool) async {
        await action(playing)
    }
}

/// Permite a la app y a la extensión incluir los intents de este paquete en sus metadatos.
public struct WidgetSharedIntentsPackage: AppIntentsPackage {}
