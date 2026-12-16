import UIKit

/// Pide al sistema no suspender la app mientras se prepara la pista siguiente: entre dos pistas
/// no suena nada, así que el modo de audio en segundo plano no basta.
@MainActor
protocol BackgroundActivity: AnyObject {
    /// Sin efecto si ya hay una petición abierta.
    func begin()
    /// Sin efecto si no hay ninguna petición abierta.
    func end()
}

@MainActor
final class SystemBackgroundActivity: BackgroundActivity {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    func begin() {
        guard identifier == .invalid else { return }
        identifier = UIApplication.shared.beginBackgroundTask(withName: "vibra.queue.advance") { [weak self] in
            // El sistema llama a este cierre en el hilo principal.
            MainActor.assumeIsolated {
                self?.end()
            }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
