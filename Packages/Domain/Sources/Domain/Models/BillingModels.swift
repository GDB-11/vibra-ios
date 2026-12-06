import Foundation

/// Resultado de una compra que no es un fallo.
public enum BillingOutcome: Hashable, Sendable {
    case completed
    /// Comprada en la tienda, pero el backend todavía no la ha aceptado: se reintentará sola.
    case awaitingRegistration
    /// Espera la aprobación de otra persona (p. ej. «Ask to Buy»).
    case pendingApproval
    /// El usuario cerró la hoja de pago.
    case cancelled
}

public enum BillingError: Error, Hashable, Sendable {
    case offline
    case sessionExpired
    case serverUnavailable
    /// El usuario ya tiene ese contenido (doble compra).
    case alreadyOwned
    /// La tienda no tiene el producto o la API no entregó su identificador.
    case productUnavailable
    /// StoreKit no pudo verificar la transacción.
    case unverified
    /// El backend no acepta la transacción; se volverá a intentar al restaurar.
    case rejected
    case demoModeDisabled
    case noActiveSubscription
    case unexpected
}

public struct PurchaseRecord: Identifiable, Hashable, Sendable {
    public enum ItemType: Hashable, Sendable {
        case track
        case album
    }

    public let id: String
    public let itemType: ItemType
    /// Código público de la pista o del álbum.
    public let itemID: String
    public let price: Money
    public let purchasedAt: Date

    public init(id: String, itemType: ItemType, itemID: String, price: Money, purchasedAt: Date) {
        self.id = id
        self.itemType = itemType
        self.itemID = itemID
        self.price = price
        self.purchasedAt = purchasedAt
    }
}
