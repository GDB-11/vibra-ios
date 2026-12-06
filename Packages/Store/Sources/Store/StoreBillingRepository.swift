import Domain
import Foundation

/// `BillingRepository` sobre StoreKit y el backend (VIBR2-1131).
///
/// Compra con `PurchaseService`, lee planes y compras del catálogo de facturación y los derechos
/// y la cancelación de `StoreTransactionRepository`. Todos los fallos salen como `BillingError`.
public struct StoreBillingRepository: BillingRepository {
    private let purchases: PurchaseService
    private let transactions: any StoreTransactionRepository
    private let catalog: any BillingCatalogRepository

    public init(
        purchases: PurchaseService,
        transactions: any StoreTransactionRepository,
        catalog: any BillingCatalogRepository
    ) {
        self.purchases = purchases
        self.transactions = transactions
        self.catalog = catalog
    }

    public func entitlements() async throws -> Entitlements {
        try await mappingBillingErrors { try await transactions.entitlements() }
    }

    public func plans() async throws -> [Plan] {
        try await catalog.plans()
    }

    public func purchases(cursor: String?) async throws -> Page<PurchaseRecord> {
        try await catalog.purchases(cursor: cursor)
    }

    public func subscribe(toPlan id: Plan.ID) async throws -> BillingOutcome {
        let plans = try await catalog.plans()
        guard let productID = plans.first(where: { $0.id == id })?.storeProductID else {
            throw BillingError.productUnavailable
        }
        let current = try await entitlements()
        // Una suscripción que ya no se renovará sí se puede volver a contratar.
        if let subscription = current.subscription, subscription.status == .active,
           !subscription.cancelsAtPeriodEnd {
            throw BillingError.alreadyOwned
        }
        return try await buy(productID)
    }

    public func purchaseTrack(_ track: Track) async throws -> BillingOutcome {
        let current = try await entitlements()
        if current.purchasedTrackIDs.contains(track.id) || current.purchasedAlbumIDs.contains(track.albumID) {
            throw BillingError.alreadyOwned
        }
        return try await buy(track.storeProductID)
    }

    public func purchaseAlbum(_ album: Album) async throws -> BillingOutcome {
        let current = try await entitlements()
        if current.purchasedAlbumIDs.contains(album.id) { throw BillingError.alreadyOwned }
        return try await buy(album.storeProductID)
    }

    public func restorePurchases() async throws -> Entitlements {
        try await mappingBillingErrors { try await purchases.restorePurchases() }
    }

    public func cancelSubscription() async throws -> Entitlements {
        try await mappingBillingErrors { try await transactions.cancelSubscription() }
    }

    private func buy(_ productID: String?) async throws -> BillingOutcome {
        guard let productID else { throw BillingError.productUnavailable }
        let outcome = try await mappingBillingErrors { try await purchases.purchase(productID: productID) }
        switch outcome {
        case .completed: return .completed
        case .awaitingRegistration: return .awaitingRegistration
        case .pendingApproval: return .pendingApproval
        case .cancelled: return .cancelled
        case .rejected: throw BillingError.rejected
        }
    }
}

/// Traduce los fallos de StoreKit y del backend. No conserva el error original: podría traer datos
/// de la solicitud.
private func mappingBillingErrors<Value: Sendable>(
    _ operation: () async throws -> Value
) async throws -> Value {
    do {
        return try await operation()
    } catch {
        switch error {
        case is CancellationError:
            throw CancellationError()
        case let error as BillingError:
            throw error
        case let error as PurchaseError:
            switch error {
            case .sessionRequired: throw BillingError.sessionExpired
            case .productNotFound: throw BillingError.productUnavailable
            case .unverified: throw BillingError.unverified
            case .restoreIncomplete: throw BillingError.serverUnavailable
            }
        case let error as StoreTransactionError:
            switch error {
            case .offline: throw BillingError.offline
            case .sessionExpired: throw BillingError.sessionExpired
            case .serverUnavailable: throw BillingError.serverUnavailable
            case .demoModeDisabled: throw BillingError.demoModeDisabled
            case .duplicatePurchase: throw BillingError.alreadyOwned
            case .productNotFound: throw BillingError.productUnavailable
            case .invalidRequest, .idempotencyKeyReused: throw BillingError.rejected
            case .noActiveSubscription: throw BillingError.noActiveSubscription
            case .unexpected: throw BillingError.unexpected
            }
        case let error as URLError:
            throw error.code == .cancelled ? CancellationError() : BillingError.offline
        default:
            throw BillingError.unexpected
        }
    }
}
