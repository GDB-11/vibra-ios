#if DEBUG
import Domain
import Foundation
import Observation

/// Hoja «Gestionar suscripción» de la tienda simulada. Sustituye a la de Apple, que no conoce
/// las suscripciones simuladas.
@Observable
@MainActor
public final class DemoManageSubscriptionViewModel {
    public enum State: Equatable, Sendable {
        case loading
        case loaded(Entitlements)
        case failed
    }

    public private(set) var state = State.loading
    public private(set) var isCancelling = false
    public private(set) var cancellationFailed = false
    public var isConfirming = false

    @ObservationIgnored private let billing: any BillingRepository
    @ObservationIgnored private let entitlements: any EntitlementsProviding

    public init(billing: any BillingRepository, entitlements: any EntitlementsProviding) {
        self.billing = billing
        self.entitlements = entitlements
    }

    private var subscription: SubscriptionState? {
        guard case .loaded(let loaded) = state else { return nil }
        return loaded.subscription
    }

    public var planName: String {
        switch subscription?.interval {
        case .monthly: String(localized: "Plan mensual")
        case .annual: String(localized: "Plan anual")
        case nil: String(localized: "Sin suscripción")
        }
    }

    public var summary: SubscriptionSummary {
        guard case .loaded(let loaded) = state else { return SubscriptionSummary(entitlements: nil) }
        return SubscriptionSummary(entitlements: loaded)
    }

    /// Con hora: los periodos simulados duran minutos.
    public var expirationText: String? {
        subscription?.currentPeriodEnd.formatted(date: .abbreviated, time: .standard)
    }

    public var canCancel: Bool {
        guard let subscription else { return false }
        return subscription.status == .active && !subscription.cancelsAtPeriodEnd
    }

    public var endsAtPeriodEnd: Bool {
        guard let subscription else { return false }
        return subscription.status == .active && subscription.cancelsAtPeriodEnd
    }

    public func load() async {
        do {
            state = .loaded(try await billing.entitlements())
        } catch is CancellationError {
            return
        } catch {
            state = .failed
        }
    }

    public func requestCancellation() {
        guard canCancel, !isCancelling else { return }
        isConfirming = true
    }

    public func confirmCancellation() async {
        guard canCancel, !isCancelling else { return }
        isCancelling = true
        cancellationFailed = false
        defer { isCancelling = false }
        do {
            state = .loaded(try await billing.cancelSubscription())
            await entitlements.refresh()
        } catch is CancellationError {
            return
        } catch BillingError.noActiveSubscription {
            // Caducó mientras la hoja estaba abierta: se muestra lo que diga el backend.
            await load()
            await entitlements.refresh()
        } catch {
            cancellationFailed = true
        }
    }
}
#endif
