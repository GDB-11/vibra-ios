import MediaPlayer

/// Órdenes de la pantalla de bloqueo, el Centro de control y los auriculares.
enum RemoteCommand: Equatable, Sendable {
    case play
    case pause
    case togglePlayPause
    case seek(seconds: Double)
    case next
    case previous
}

@MainActor
protocol RemoteCommandHandling: AnyObject {
    var onCommand: (@MainActor (RemoteCommand) -> Void)? { get set }

    /// `skipping` activa además «anterior» y «siguiente».
    func enable(skipping: Bool)
    func disable()
}

@MainActor
final class SystemRemoteCommandController: RemoteCommandHandling {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?

    private var isRegistered = false

    func enable(skipping: Bool) {
        register()
        setEnabled(true, skipping: skipping)

        // Con los saltos de unos segundos activos, el sistema los muestra en lugar de anterior y siguiente.
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
    }

    func disable() {
        guard isRegistered else { return }
        setEnabled(false, skipping: false)
    }

    private func setEnabled(_ isEnabled: Bool, skipping: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = isEnabled
        center.pauseCommand.isEnabled = isEnabled
        center.togglePlayPauseCommand.isEnabled = isEnabled
        center.changePlaybackPositionCommand.isEnabled = isEnabled
        center.nextTrackCommand.isEnabled = skipping
        center.previousTrackCommand.isEnabled = skipping
    }

    private func register() {
        guard !isRegistered else { return }
        isRegistered = true

        let center = MPRemoteCommandCenter.shared()
        addTarget(center.playCommand, sending: .play)
        addTarget(center.pauseCommand, sending: .pause)
        addTarget(center.togglePlayPauseCommand, sending: .togglePlayPause)
        addTarget(center.nextTrackCommand, sending: .next)
        addTarget(center.previousTrackCommand, sending: .previous)

        // `@Sendable` impide que el cierre herede el actor principal: el sistema no garantiza
        // el hilo y un cierre aislado fallaría en ejecución.
        center.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let seconds = event.positionTime
            Task { @MainActor [weak self] in
                self?.onCommand?(.seek(seconds: seconds))
            }
            return .success
        }
    }

    private func addTarget(_ command: MPRemoteCommand, sending remoteCommand: RemoteCommand) {
        command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onCommand?(remoteCommand)
            }
            return .success
        }
    }
}
