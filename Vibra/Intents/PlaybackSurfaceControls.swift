import Domain
import os
import Playback

extension PlaybackSurfaceHandler {
    static func live(playback: any PlaybackControlling) -> PlaybackSurfaceHandler {
        PlaybackSurfaceHandler { playing in
            let logger = Logger(subsystem: "vibra.Vibra", category: "PlaybackButton")
            let before = String(describing: playback.nowPlaying?.isPlaying)
            logger.notice("antes: isPlaying=\(before, privacy: .public)")
            _ = await PlaybackCommands(playback: playback).setPlaying(playing)
            let after = String(describing: playback.nowPlaying?.isPlaying)
            logger.notice("después: isPlaying=\(after, privacy: .public)")
            // Siempre, también si no había canción: es lo que vacía un widget que quedó atrasado
            // cuando el sistema cerró la app.
            await PlaybackSurfaces.sync(with: playback.nowPlaying)
        }
    }
}
