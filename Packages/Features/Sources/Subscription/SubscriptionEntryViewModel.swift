import Domain
import Observation

/// Decide qué se abre desde la insignia, Cuenta y Biblioteca: el muro de pago o el estado
/// de la suscripción (VIBR2-1255).
@Observable
@MainActor
public final class SubscriptionEntryViewModel {
    public enum Destination: Equatable, Sendable {
        /// Aún no se conocen los derechos: no se ofrece nada.
        case loading
        case failed
        case paywall
        case status
    }

    public private(set) var destination: Destination = .loading

    private let entitlements: any EntitlementsProviding

    public init(entitlements: any EntitlementsProviding) {
        self.entitlements = entitlements
        resolve()
    }

    public var currentEntitlements: Entitlements? { entitlements.entitlements }

    /// Se decide una sola vez, con los primeros derechos conocidos. Después cada pantalla se queda
    /// abierta: el muro de pago se cierra solo al contratar y el estado muestra la caducidad.
    public func resolve() {
        guard destination == .loading || destination == .failed,
              let current = entitlements.entitlements
        else { return }
        destination = current.hasActiveSubscription ? .status : .paywall
    }

    public func load() async {
        resolve()
        guard destination == .loading || destination == .failed else { return }
        destination = .loading
        await entitlements.refresh()
        resolve()
        // `refresh()` no lanza: si falló, sigue sin haber derechos.
        if destination == .loading, !Task.isCancelled { destination = .failed }
    }

    /// El usuario pide los planes desde la pantalla de estado, cuando ya no tiene acceso.
    public func showPlans() {
        guard let current = entitlements.entitlements, !current.hasActiveSubscription else { return }
        destination = .paywall
    }
}
