import Domain

/// Órdenes de reproducción que esperan el resultado, para quien no tiene una pantalla donde verlo
/// (Siri, Atajos, el widget y la Live Activity).
///
/// No decide quién puede oír qué: pide la pista y cuenta lo que respondió el backend (decisión 009).
@MainActor
public struct PlaybackCommands {
    public enum Outcome: Equatable, Sendable {
        case playing(Track)
        /// Sin acceso a la pista completa: suena la vista previa.
        case preview(Track)
        /// Sin acceso y sin vista previa.
        case locked(Track)
        case paused
        case failed(ContentError)
        /// No hay ninguna pista abierta.
        case nothingToPlay
        /// Otra orden llegó antes de que esta terminara.
        case superseded
    }

    private let playback: any PlaybackControlling

    public init(playback: any PlaybackControlling) {
        self.playback = playback
    }

    public func play(_ track: Track) async -> Outcome {
        playback.play(track, isPreview: false)
        await playback.waitUntilLoaded()

        // Se atiende aquí el bloqueo, para que la app no abra además la hoja de bloqueo.
        if case .locked(let locked, hasPreview: true) = playback.issue, locked.id == track.id {
            playback.clearIssue()
            playback.play(track, isPreview: true)
            await playback.waitUntilLoaded()
        }
        return outcome(for: track)
    }

    /// Reanuda la pista abierta.
    public func resume() async -> Outcome {
        guard let current = playback.nowPlaying else { return .nothingToPlay }
        if !current.isPlaying {
            playback.togglePlayPause()
        }
        // En una cola, reanudar puede pasar a otra pista: se cuenta la que quedó.
        let requested = playback.nowPlaying?.track ?? current.track
        await playback.waitUntilLoaded()
        return outcome(for: playback.nowPlaying?.track ?? requested)
    }

    public func pause() -> Outcome {
        guard let current = playback.nowPlaying else { return .nothingToPlay }
        if current.isPlaying {
            playback.togglePlayPause()
        }
        return .paused
    }

    /// Deja la pista abierta sonando o en pausa, para los botones del widget y la Live Activity.
    ///
    /// Recibe el estado pedido en vez de alternar: un botón con el icono atrasado no hace lo contrario
    /// de lo que muestra. Una pista terminada cuenta como ninguna, igual que fuera de la app.
    public func setPlaying(_ playing: Bool) async -> Outcome {
        guard let current = playback.nowPlaying, !current.isFinished else { return .nothingToPlay }
        return playing ? await resume() : pause()
    }

    private func outcome(for track: Track) -> Outcome {
        switch playback.issue {
        case .locked(let locked, _) where locked.id == track.id:
            playback.clearIssue()
            return .locked(track)
        case .downloadLocked(let locked) where locked.id == track.id:
            // Se conserva para que la app también muestre el aviso.
            return .locked(track)
        case .failed(let failed, let reason) where failed.id == track.id:
            // Se conserva para que la app también muestre el aviso.
            return .failed(reason)
        default:
            break
        }
        guard let nowPlaying = playback.nowPlaying, nowPlaying.track.id == track.id else { return .superseded }
        return nowPlaying.isPreview ? .preview(track) : .playing(track)
    }
}
