import Domain
import Foundation
import Observation

@Observable
@MainActor
public final class PlayerViewModel {
    private let playback: any PlaybackControlling
    private let likes: LikesStore
    /// Posición bajo el dedo mientras se arrastra la barra, ligada a la pista en la que empezó.
    private var scrub: (trackID: String, seconds: Int)?
    private static let adjustmentStepSeconds = 10

    public init(playback: any PlaybackControlling, likes: LikesStore) {
        self.playback = playback
        self.likes = likes
    }

    public var nowPlaying: NowPlaying? { playback.nowPlaying }
    public var issue: PlaybackIssue? { playback.issue }
    public var canSeek: Bool { playback.canSeek }
    public var hasQueue: Bool { playback.hasQueue }

    /// Lo que pintan la barra y los tiempos: durante un arrastre manda el dedo, no el audio.
    public var displayedNowPlaying: NowPlaying? {
        guard let current = nowPlaying, let scrub, scrub.trackID == current.track.id else { return nowPlaying }
        return NowPlaying(
            track: current.track,
            elapsedSeconds: min(scrub.seconds, current.durationSeconds),
            durationSeconds: current.durationSeconds,
            isPlaying: current.isPlaying,
            isPreview: current.isPreview
        )
    }

    public func scrub(toFraction fraction: Double) {
        guard canSeek, fraction.isFinite, let current = nowPlaying else { return }
        let clamped = min(max(fraction, 0), 1)
        scrub = (current.track.id, Int((clamped * Double(current.durationSeconds)).rounded()))
    }

    /// Salta a la posición en la que se soltó, salvo que la pista haya cambiado durante el arrastre.
    public func endScrub() {
        guard let finished = scrub else { return }
        scrub = nil
        guard canSeek, finished.trackID == nowPlaying?.track.id else { return }
        playback.seek(to: Double(finished.seconds))
    }

    public func cancelScrub() {
        scrub = nil
    }

    public func seekForward() { seek(by: Self.adjustmentStepSeconds) }
    public func seekBackward() { seek(by: -Self.adjustmentStepSeconds) }

    private func seek(by seconds: Int) {
        guard canSeek, let current = nowPlaying else { return }
        playback.seek(to: Double(current.elapsedSeconds + seconds))
    }

    public func dismissIssue() { playback.clearIssue() }

    /// Texto del fallo, o `nil` si no hay ninguno que avisar.
    public static func failureMessage(for issue: PlaybackIssue?) -> String? {
        if case .downloadLocked = issue {
            return String(localized: "Esta descarga está bloqueada. Conéctate a internet y comprueba que tu suscripción siga activa.")
        }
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

    public var isCurrentTrackLiked: Bool {
        nowPlaying.map { likes.isLiked($0.track.id) } ?? false
    }

    public var likeErrorMessage: String? { likes.errorMessage }

    public func dismissLikeError() { likes.dismissError() }

    public func toggleLikeCurrentTrack() async {
        guard let track = nowPlaying?.track else { return }
        await likes.toggle(track.id)
    }
}
