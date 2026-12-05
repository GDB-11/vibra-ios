import Domain
import Foundation
import OSLog

/// Producto de la tienda, listo para mostrar.
public struct StoreProduct: Identifiable, Hashable, Sendable {
    /// `storeProductId` de la API.
    public let id: String
    public let displayName: String
    /// Precio ya formateado por la tienda.
    public let displayPrice: String

    public init(id: String, displayName: String, displayPrice: String) {
        self.id = id
        self.displayName = displayName
        self.displayPrice = displayPrice
    }
}

/// Motivo por el que una transacción no se puede registrar tal como está. No se finaliza:
/// se vuelve a intentar al abrir la app de nuevo y al restaurar compras.
public enum StoreRejection: Equatable, Sendable {
    case invalidRequest
    case productNotFound
    case idempotencyKeyReused
    /// Una suscripción sin fecha de caducidad no se puede enviar.
    case missingExpirationDate
}

public enum PurchaseOutcome: Equatable, Sendable {
    /// Registrada en el backend. `nil` si no se pudieron leer los derechos; llegarán como evento.
    case completed(Entitlements?)
    /// Comprada, pero el backend todavía no la ha aceptado. Se reintentará.
    case awaitingRegistration
    /// Comprada, pero el backend no la acepta (ver `StoreRejection`).
    case rejected(StoreRejection)
    /// Pendiente de aprobación; si llega, entra por `Transaction.updates`.
    case pendingApproval
    case cancelled
}

public enum PurchaseError: Error, Equatable, Sendable {
    case sessionRequired
    case productNotFound
    /// StoreKit no pudo verificar la transacción: no se envía.
    case unverified
    /// Quedan compras por registrar; se reintentará.
    case restoreIncomplete
}

public enum StoreEvent: Equatable, Sendable {
    case entitlementsChanged(Entitlements)
    case transactionRejected(productID: String, reason: StoreRejection)
}

/// Transacción verificada por StoreKit.
struct StoreTransaction: Sendable {
    enum Kind: Sendable {
        case autoRenewable
        case nonConsumable
        /// Vibra no vende otros tipos: no se tocan.
        case unsupported
    }

    let id: String
    let productID: String
    let kind: Kind
    let purchaseDate: Date
    let expirationDate: Date?
    let revocationDate: Date?
    /// Cuenta de Vibra que compró. `nil` en las creadas fuera de la app.
    let appAccountToken: UUID?
    let finish: @Sendable () async -> Void

    /// Distingue transacciones aunque Xcode repitiera los identificadores.
    var contentKey: String {
        "\(id)|\(productID)|\(purchaseDate.milliseconds)|\(expirationDate?.milliseconds ?? -1)"
    }

    func belongs(to accountID: String) -> Bool {
        appAccountToken == nil || appAccountToken == UUID(uuidString: accountID)
    }
}

enum StoreVerification: Sendable {
    case verified(StoreTransaction)
    case unverified(productID: String)
}

extension Date {
    var milliseconds: Int64 {
        Int64((timeIntervalSince1970 * 1000).rounded())
    }
}

/// Nunca se registran tokens, claves, URL ni errores completos del cliente.
let storeLogger = Logger(subsystem: "vibra.Vibra", category: "StoreKit")
