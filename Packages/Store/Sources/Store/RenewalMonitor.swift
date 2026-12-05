import Domain
import Foundation

enum RenewalCheck: Equatable, Sendable {
    case nothingToReport
    /// El backend ya conoce la cancelación; estos son los derechos actuales.
    case reported(Entitlements)
    case retryLater
    case sessionExpired
}

/// Detecta que se desactivó la renovación automática y lo comunica al backend (VIBR2-1126).
///
/// No guarda estado propio: `cancelAtPeriodEnd` en el backend indica si ya se comunicó.
struct RenewalMonitor: Sendable {
    let repository: any StoreTransactionRepository
    let gateway: any StoreKitGateway
    let now: @Sendable () -> Date

    func reportCancellation(accountID: String) async -> RenewalCheck {
        let current = now()
        let running = await gateway.renewalSnapshots().filter { snapshot in
            guard let expiration = snapshot.expirationDate, expiration > current else { return false }
            // La renovación desactivada por otra cuenta no cancela la de esta.
            return snapshot.appAccountToken == nil || snapshot.appAccountToken == UUID(uuidString: accountID)
        }
        guard !running.isEmpty, running.allSatisfy({ !$0.willAutoRenew }) else { return .nothingToReport }

        do {
            let entitlements = try await repository.entitlements()
            guard let subscription = entitlements.subscription,
                  subscription.status == .active,
                  !subscription.cancelsAtPeriodEnd
            else { return .nothingToReport }

            do {
                let updated = try await repository.cancelSubscription()
                storeLogger.notice("Cancelación de la renovación comunicada")
                return .reported(updated)
            } catch StoreTransactionError.noActiveSubscription {
                return .reported(try await repository.entitlements())
            }
        } catch StoreTransactionError.sessionExpired {
            return .sessionExpired
        } catch is CancellationError {
            return .nothingToReport
        } catch {
            storeLogger.notice("No se pudo comunicar la cancelación; se reintentará")
            return .retryLater
        }
    }
}
