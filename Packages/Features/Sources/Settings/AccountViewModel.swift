import Domain
import Foundation
import Observation

public struct AccountContent: Sendable {
    public let user: UserProfile
    public let entitlements: Entitlements
}

@Observable
@MainActor
public final class AccountViewModel {
    public private(set) var state: LoadState<AccountContent> = .idle
    public private(set) var purchases: [PurchaseRecord] = []
    /// Cursor de la página siguiente de compras; `nil` cuando no hay más.
    public private(set) var purchasesCursor: String?
    public private(set) var purchasesFailed = false
    public private(set) var isLoadingPurchases = false
    public private(set) var isCancelling = false
    public var notice: BillingNotice?

    private let auth: any AuthRepository
    private let billing: any BillingRepository
    private let entitlements: (any EntitlementsProviding)?

    public init(
        auth: any AuthRepository,
        billing: any BillingRepository,
        entitlements: (any EntitlementsProviding)? = nil
    ) {
        self.auth = auth
        self.billing = billing
        self.entitlements = entitlements
    }

    /// Los derechos compartidos de la app, que cambian al comprar o cancelar; si no hay, los de la carga.
    public var currentEntitlements: Entitlements? {
        entitlements?.entitlements ?? state.value?.entitlements
    }

    public var subscriptionSummary: SubscriptionSummary {
        SubscriptionSummary(entitlements: currentEntitlements)
    }

    /// Solo se puede cancelar una suscripción activa que todavía se renueva.
    public var canCancelSubscription: Bool {
        guard let subscription = currentEntitlements?.subscription else { return false }
        return subscription.status == .active && !subscription.cancelsAtPeriodEnd
    }

    public func load() async {
        state = state.reloading
        do {
            let user = try await auth.currentUser()
            let entitlements = try await billing.entitlements()
            state = .loaded(AccountContent(user: user, entitlements: entitlements))
        } catch is CancellationError {
            return
        } catch {
            state = .failed
            return
        }
        await loadPurchases(reset: true)
    }

    public func loadMorePurchases() async {
        guard purchasesCursor != nil || purchasesFailed else { return }
        await loadPurchases(reset: false)
    }

    private func loadPurchases(reset: Bool) async {
        guard !isLoadingPurchases else { return }
        isLoadingPurchases = true
        defer { isLoadingPurchases = false }
        do {
            let page = try await billing.purchases(cursor: reset ? nil : purchasesCursor)
            purchases = reset ? page.items : purchases + page.items
            purchasesCursor = page.nextCursor
            purchasesFailed = false
        } catch is CancellationError {
            return
        } catch {
            // El resto de la cuenta sigue siendo útil: solo la lista de compras ofrece reintentar.
            purchasesFailed = true
        }
    }

    /// Cancela la renovación. El acceso dura hasta el fin del periodo.
    public func cancelSubscription() async {
        guard canCancelSubscription, !isCancelling else { return }
        isCancelling = true
        notice = nil
        defer { isCancelling = false }
        do {
            let updated = try await billing.cancelSubscription()
            if let user = state.value?.user {
                state = .loaded(AccountContent(user: user, entitlements: updated))
            }
            await entitlements?.refresh()
            if let end = updated.subscription?.currentPeriodEnd {
                notice = .info(String(localized: "Suscripción cancelada. Conservas el acceso hasta el \(end.formatted(date: .long, time: .omitted))."))
            } else {
                notice = .info(String(localized: "Suscripción cancelada."))
            }
        } catch is CancellationError {
            return
        } catch let error as BillingError {
            notice = BillingNotice(error: error)
        } catch {
            notice = BillingNotice(error: .unexpected)
        }
    }

    /// Cierra la sesión local aunque falle la llamada remota.
    public func signOut() async {
        try? await auth.signOut()
    }
}
