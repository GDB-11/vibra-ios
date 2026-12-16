#if DEBUG
import Domain
import Foundation

/// Lo que muestra el diálogo de compra simulada.
public struct DemoPurchasePrompt: Equatable, Sendable {
    public let productName: String
    public let price: Money
}

public typealias DemoPurchaseConfirmation = @MainActor @Sendable (DemoPurchasePrompt) async -> Bool

/// Pide confirmación antes de comprar, con el nombre y el precio que da el backend.
/// Si se cancela, no se crea ninguna transacción.
struct DemoBillingRepository: BillingRepository {
    let base: any BillingRepository
    let confirm: DemoPurchaseConfirmation
    /// Se llama antes de cancelar: una renovación pendiente, enviada después, desharía la cancelación.
    let willCancel: @Sendable () async throws -> Void

    func entitlements() async throws -> Entitlements {
        try await base.entitlements()
    }

    func plans() async throws -> [Plan] {
        try await base.plans()
    }

    func purchases(cursor: String?) async throws -> Page<PurchaseRecord> {
        try await base.purchases(cursor: cursor)
    }

    func subscribe(toPlan id: Plan.ID) async throws -> BillingOutcome {
        guard let plan = try await base.plans().first(where: { $0.id == id }) else {
            throw BillingError.productUnavailable
        }
        let name = switch plan.interval {
        case .monthly: String(localized: "Vibra Premium mensual")
        case .annual: String(localized: "Vibra Premium anual")
        }
        guard await confirm(DemoPurchasePrompt(productName: name, price: plan.price)) else { return .cancelled }
        return try await base.subscribe(toPlan: id)
    }

    func purchaseTrack(_ track: Track) async throws -> BillingOutcome {
        guard await confirm(DemoPurchasePrompt(productName: track.title, price: track.price)) else { return .cancelled }
        return try await base.purchaseTrack(track)
    }

    func purchaseAlbum(_ album: Album) async throws -> BillingOutcome {
        guard await confirm(DemoPurchasePrompt(productName: album.title, price: album.price)) else { return .cancelled }
        return try await base.purchaseAlbum(album)
    }

    func restorePurchases() async throws -> Entitlements {
        try await base.restorePurchases()
    }

    func cancelSubscription() async throws -> Entitlements {
        try await willCancel()
        return try await base.cancelSubscription()
    }
}
#endif
