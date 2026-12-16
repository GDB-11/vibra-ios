import Foundation
import StoreKit

/// Estado de renovación de una suscripción en curso, ya verificado.
struct RenewalSnapshot: Sendable {
    let willAutoRenew: Bool
    let expirationDate: Date?
    let appAccountToken: UUID?
}

enum GatewayPurchase: Sendable {
    case success(StoreVerification)
    case pending
    case cancelled
}

/// Lo que el servicio necesita de StoreKit. Permite probar las reglas sin la tienda.
protocol StoreKitGateway: Sendable {
    func products(ids: [String]) async throws -> [StoreProduct]
    func purchase(productID: String, accountToken: UUID) async throws -> GatewayPurchase
    func transactionUpdates() -> AsyncStream<StoreVerification>
    func renewalChanges() -> AsyncStream<Void>
    func unfinishedTransactions() async -> [StoreVerification]
    func currentEntitlements() async -> [StoreVerification]
    func renewalSnapshots() async -> [RenewalSnapshot]
    /// Sincroniza con la tienda. Puede pedir autenticación: solo a petición del usuario.
    func sync() async throws
    /// Se llama antes de cada pasada con sesión iniciada. StoreKit no lo necesita; la tienda
    /// simulada crea aquí sus renovaciones.
    func prepareTransactions(accountID: String) async
}

extension StoreKitGateway {
    func prepareTransactions(accountID: String) async {}
}

struct LiveStoreKitGateway: StoreKitGateway {
    func products(ids: [String]) async throws -> [StoreProduct] {
        try await Product.products(for: ids).map {
            StoreProduct(id: $0.id, displayName: $0.displayName, displayPrice: $0.displayPrice)
        }
    }

    func purchase(productID: String, accountToken: UUID) async throws -> GatewayPurchase {
        guard let product = try await Product.products(for: [productID]).first else {
            throw PurchaseError.productNotFound
        }
        switch try await product.purchase(options: [.appAccountToken(accountToken)]) {
        case .success(let result):
            return .success(Self.verification(result))
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .pending
        }
    }

    func transactionUpdates() -> AsyncStream<StoreVerification> {
        AsyncStream { continuation in
            let task = Task {
                for await result in Transaction.updates {
                    continuation.yield(Self.verification(result))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func renewalChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await _ in Product.SubscriptionInfo.Status.updates {
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func unfinishedTransactions() async -> [StoreVerification] {
        var results: [StoreVerification] = []
        for await result in Transaction.unfinished {
            results.append(Self.verification(result))
        }
        return results
    }

    func currentEntitlements() async -> [StoreVerification] {
        var results: [StoreVerification] = []
        for await result in Transaction.currentEntitlements {
            results.append(Self.verification(result))
        }
        return results
    }

    func renewalSnapshots() async -> [RenewalSnapshot] {
        // Los grupos salen de las transacciones: la app no fija ningún identificador.
        var groupIDs: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, let groupID = transaction.subscriptionGroupID {
                groupIDs.insert(groupID)
            }
        }

        var snapshots: [RenewalSnapshot] = []
        for groupID in groupIDs {
            guard let statuses = try? await Product.SubscriptionInfo.status(for: groupID) else { continue }
            for status in statuses {
                guard status.state == .subscribed || status.state == .inGracePeriod
                        || status.state == .inBillingRetryPeriod,
                      case .verified(let renewal) = status.renewalInfo,
                      case .verified(let transaction) = status.transaction
                else { continue }
                snapshots.append(RenewalSnapshot(
                    willAutoRenew: renewal.willAutoRenew,
                    expirationDate: transaction.expirationDate,
                    appAccountToken: transaction.appAccountToken
                ))
            }
        }
        return snapshots
    }

    func sync() async throws {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            throw CancellationError()
        }
    }

    private static func verification(_ result: VerificationResult<Transaction>) -> StoreVerification {
        switch result {
        case .unverified(let transaction, _):
            return .unverified(productID: transaction.productID)
        case .verified(let transaction):
            let kind: StoreTransaction.Kind = switch transaction.productType {
            case .autoRenewable: .autoRenewable
            case .nonConsumable: .nonConsumable
            default: .unsupported
            }
            return .verified(StoreTransaction(
                id: String(transaction.id),
                productID: transaction.productID,
                kind: kind,
                purchaseDate: transaction.purchaseDate,
                expirationDate: transaction.expirationDate,
                revocationDate: transaction.revocationDate,
                appAccountToken: transaction.appAccountToken,
                finish: { await transaction.finish() }
            ))
        }
    }
}
