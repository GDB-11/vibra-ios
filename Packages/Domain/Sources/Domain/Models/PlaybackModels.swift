import Foundation

/// Resultado de `GET /v1/tracks/{id}/stream`.
public enum StreamAccess: Hashable, Sendable {
    /// `200`: URL firmada de la pista completa.
    case granted(url: URL)
    /// `403`: sin derechos; solo se ofrece la vista previa de 30 s, si la pista la tiene.
    case locked(previewURL: URL?)
}

/// Motivo por el que una pista no suena y que la interfaz debe mostrar.
public enum PlaybackIssue: Equatable, Sendable {
    /// El backend negó la pista completa.
    case locked(track: Track, hasPreview: Bool)
    case failed(track: Track, reason: ContentError)
    /// Hay una descarga, pero su periodo terminó y no se pudo confirmar una renovación.
    case downloadLocked(track: Track)
}

public struct NowPlaying: Hashable, Sendable {
    public let track: Track
    public let elapsedSeconds: Int
    public let durationSeconds: Int
    public let isPlaying: Bool
    public let isPreview: Bool
    /// La pista llegó al final y sigue cargada para volver a empezar. Fuera de la app (widget y
    /// Live Activity) cuenta como que no suena nada.
    public let isFinished: Bool

    public init(
        track: Track,
        elapsedSeconds: Int,
        durationSeconds: Int,
        isPlaying: Bool,
        isPreview: Bool,
        isFinished: Bool = false
    ) {
        self.track = track
        self.elapsedSeconds = elapsedSeconds
        self.durationSeconds = durationSeconds
        self.isPlaying = isPlaying
        self.isPreview = isPreview
        self.isFinished = isFinished
    }

    /// Avance entre 0 y 1.
    public var progress: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(Double(elapsedSeconds) / Double(durationSeconds), 0), 1)
    }

    public var remainingSeconds: Int {
        max(durationSeconds - elapsedSeconds, 0)
    }
}
