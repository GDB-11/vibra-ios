import Foundation

/// Aviso de facturación que una pantalla muestra al usuario: un error o una información.
public struct BillingNotice: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case info
        case error
    }

    public let kind: Kind
    public let text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }

    public static func info(_ text: String) -> BillingNotice { BillingNotice(kind: .info, text: text) }

    /// Los textos no incluyen datos de la cuenta, de la solicitud ni de la respuesta.
    public init(error: BillingError) {
        let text = switch error {
        case .offline:
            String(localized: "No hay conexión con el servidor. Revisa tu red e inténtalo de nuevo.")
        case .sessionExpired:
            String(localized: "Tu sesión ha caducado. Vuelve a entrar.")
        case .serverUnavailable:
            String(localized: "El servidor no está disponible ahora. Inténtalo de nuevo en un momento.")
        case .alreadyOwned:
            String(localized: "Ya tienes este contenido.")
        case .productUnavailable:
            String(localized: "Este producto no está disponible en la tienda ahora mismo.")
        case .unverified:
            String(localized: "No se pudo verificar la compra con la tienda.")
        case .rejected:
            String(localized: "La tienda aceptó la compra, pero Vibra no pudo registrarla. Pulsa «Restaurar compras» para reintentarlo.")
        case .demoModeDisabled:
            String(localized: "El servidor no acepta compras de demostración ahora mismo.")
        case .noActiveSubscription:
            String(localized: "No tienes una suscripción activa que cancelar.")
        case .unexpected:
            String(localized: "Algo ha salido mal. Inténtalo de nuevo.")
        }
        self.init(kind: .error, text: text)
    }

    /// `nil` cuando la compra terminó y no hace falta avisar de nada.
    public init?(outcome: BillingOutcome) {
        switch outcome {
        case .completed:
            return nil
        case .awaitingRegistration:
            self = .info(String(localized: "Compra realizada. Se registrará en cuanto haya conexión con el servidor."))
        case .pendingApproval:
            self = .info(String(localized: "Compra pendiente de aprobación. Tendrás acceso en cuanto se apruebe."))
        case .cancelled:
            self = .info(String(localized: "Compra cancelada."))
        }
    }
}
