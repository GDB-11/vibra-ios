import AppIntents
import Domain
import Playback
import WidgetShared

extension PlaybackSurfaceHandler {
    static func live(playback: any PlaybackControlling) -> PlaybackSurfaceHandler {
        PlaybackSurfaceHandler { playing in
            _ = await PlaybackCommands(playback: playback).setPlaying(playing)
            // Siempre, también si no había canción: es lo que vacía un widget que quedó atrasado
            // cuando el sistema cerró la app.
            await PlaybackSurfaces.sync(with: playback.nowPlaying)
        }
    }
}

nonisolated struct VibraIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
        [WidgetSharedIntentsPackage.self]
    }
}
