import Foundation

/// Resultado de `GET /v1/tracks/{id}/download`.
public enum DownloadGrant: Hashable, Sendable {
    /// `200`: URL firmada del archivo completo. `availableUntil` es `nil` si la pista está comprada.
    case granted(url: URL, availableUntil: Date?)
    /// `403`: sin derecho a la pista completa.
    case locked
}

/// Una pista guardada o guardándose en el dispositivo.
public struct DownloadedTrack: Identifiable, Hashable, Sendable {
    public let track: Track
    /// Fin del periodo pagado que dijo el backend; `nil` si la descarga no caduca.
    public let availableUntil: Date?

    public init(track: Track, availableUntil: Date?) {
        self.track = track
        self.availableUntil = availableUntil
    }

    public var id: String { track.id }

    /// Se puede escuchar sin volver a consultar. En el instante exacto del fin ya no.
    public func isAvailable(at date: Date) -> Bool {
        availableUntil.map { date < $0 } ?? true
    }
}

public enum DownloadState: Hashable, Sendable {
    /// Avance entre 0 y 1.
    case downloading(progress: Double)
    case ready
    /// El archivo está, pero el periodo pagado terminó.
    case locked
    case failed
}

/// Qué hay en el dispositivo para reproducir una pista.
public enum LocalAudio: Hashable, Sendable {
    case notDownloaded
    case available(URL)
    /// Hay archivo, pero el periodo terminó y no se pudo confirmar una renovación.
    case locked
}
