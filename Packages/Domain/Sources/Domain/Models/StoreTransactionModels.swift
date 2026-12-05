import Foundation

/// Datos de una transacción de StoreKit que se envían al backend.
public struct StoreTransactionRegistration: Hashable, Sendable {
    public let productID: String
    public let transactionID: String
    /// Obligatoria en las suscripciones; `nil` en las compras.
    public let expiresDate: Date?

    public init(productID: String, transactionID: String, expiresDate: Date?) {
        self.productID = productID
        self.transactionID = transactionID
        self.expiresDate = expiresDate
    }
}

/// Respuestas del backend sobre transacciones y suscripción que la app trata de forma distinta.
public enum StoreTransactionError: Error, Equatable, Sendable {
    case offline
    case sessionExpired
    /// Error del servidor, límite de solicitudes o respuesta no prevista: se puede reintentar.
    case serverUnavailable
    /// El backend no acepta transacciones (403 `demo-mode-disabled`).
    case demoModeDisabled
    /// El usuario ya tiene ese contenido (409 `duplicate-purchase`).
    case duplicatePurchase
    /// El backend no acepta los datos enviados (400).
    case invalidRequest
    /// El backend no conoce el producto (404 `product-not-found`).
    case productNotFound
    /// La clave de idempotencia ya se usó con otros datos (422).
    case idempotencyKeyReused
    /// No hay suscripción vigente que cancelar (404 `no-active-subscription`).
    case noActiveSubscription
    case unexpected
}
