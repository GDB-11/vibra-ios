import Foundation

/// Estado de la suscripción tal como se muestra en Cuenta y en Biblioteca.
public struct SubscriptionSummary: Equatable, Sendable {
    public let title: String
    public let detail: String?

    public init(title: String, detail: String?) {
        self.title = title
        self.detail = detail
    }

    /// Usa el estado que entrega el backend; la app no calcula si el periodo ha vencido.
    public init(entitlements: Entitlements?) {
        guard let subscription = entitlements?.subscription else {
            self.init(title: String(localized: "Gratis"), detail: nil)
            return
        }
        let end = subscription.currentPeriodEnd.formatted(date: .long, time: .omitted)
        switch subscription.status {
        case .active where subscription.cancelsAtPeriodEnd:
            self.init(
                title: String(localized: "Premium · cancelada"),
                detail: String(localized: "No se renovará. Acceso hasta el \(end).")
            )
        case .active:
            self.init(
                title: String(localized: "Premium"),
                detail: String(localized: "Se renueva el \(end).")
            )
        case .pastDue:
            self.init(
                title: String(localized: "Pago pendiente"),
                detail: String(localized: "No se pudo renovar. Periodo hasta el \(end).")
            )
        case .canceled:
            self.init(
                title: String(localized: "Cancelada"),
                detail: String(localized: "Caducó el \(end).")
            )
        case .expired:
            self.init(
                title: String(localized: "Caducada"),
                detail: String(localized: "Caducó el \(end).")
            )
        }
    }
}
