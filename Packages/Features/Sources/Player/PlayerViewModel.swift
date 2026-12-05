import Domain
import Foundation
import Observation

@Observable
@MainActor
public final class PlayerViewModel {
    private let playback: any PlaybackControlling
    private let library: any LibraryRepository

    public init(playback: any PlaybackControlling, library: any LibraryRepository) {
        self.playback = playback
        self.library = library
    }

    public var nowPlaying: NowPlaying? { playback.nowPlaying }
    public var issue: PlaybackIssue? { playback.issue }

    public func dismissIssue() { playback.clearIssue() }

    /// Texto del fallo, o `nil` si no hay ninguno que avisar.
    public static func failureMessage(for issue: PlaybackIssue?) -> String? {
        guard case .failed(_, let reason) = issue else { return nil }
        return switch reason {
        case .offline:
            String(localized: "No se pudo reproducir: no hay conexión con el servidor.")
        case .sessionExpired:
            String(localized: "Tu sesión ha caducado. Vuelve a entrar.")
        case .notFound:
            String(localized: "El audio de esta canción no está disponible.")
        case .tooManyRequests:
            String(localized: "Demasiadas solicitudes. Espera un momento e inténtalo de nuevo.")
        case .unexpected:
            String(localized: "No se pudo reproducir la canción.")
        }
    }

    public func togglePlayPause() { playback.togglePlayPause() }
    public func skipToNext() { playback.skipToNext() }
    public func skipToPrevious() { playback.skipToPrevious() }

    /// El estado del corazón llegará del backend; por ahora solo se envía la intención.
    public func likeCurrentTrack() async {
        guard let track = nowPlaying?.track else { return }
        // Con datos de ejemplo no cambia nada. Falta mostrar el error cuando exista el backend.
        try? await library.setTrackLiked(true, trackID: track.id)
    }
}
