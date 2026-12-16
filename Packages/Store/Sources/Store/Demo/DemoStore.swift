#if DEBUG
import Domain
import Foundation

/// Compras simuladas para la `.app` de Run.cloud. La app solo la usa con `DEMO_STORE`.
public struct DemoStore: Sendable {
    public let purchases: PurchaseService
    public let billing: any BillingRepository

    /// Cada cuánto se reintenta lo pendiente y se comprueba si toca renovar.
    private static let tick = Duration.seconds(5)

    public static func make(
        transactions: any StoreTransactionRepository,
        catalog: any BillingCatalogRepository,
        confirm: @escaping DemoPurchaseConfirmation
    ) -> DemoStore {
        let store = make(
            transactions: transactions,
            catalog: catalog,
            journal: DemoTransactionJournal(fileURL: DemoTransactionJournal.defaultFileURL),
            ledger: IdempotencyLedger(
                fileURL: URL.applicationSupportDirectory.appending(path: "demo-store-idempotency.json")
            ),
            confirm: confirm
        )
        let purchases = store.purchases
        Task {
            // Sin sesión, `appBecameActive()` no hace nada.
            while true {
                do { try await Task.sleep(for: tick) } catch { return }
                await purchases.appBecameActive()
            }
        }
        return store
    }

    static func make(
        transactions: any StoreTransactionRepository,
        catalog: any BillingCatalogRepository,
        journal: DemoTransactionJournal,
        ledger: IdempotencyLedger,
        confirm: @escaping DemoPurchaseConfirmation
    ) -> DemoStore {
        let gateway = DemoStoreKitGateway(journal: journal, repository: transactions, catalog: catalog)
        let purchases = PurchaseService(repository: transactions, gateway: gateway, ledger: ledger)
        let billing = DemoBillingRepository(
            base: StoreBillingRepository(purchases: purchases, transactions: transactions, catalog: catalog),
            confirm: confirm,
            willCancel: {
                let accountID: String
                do {
                    accountID = try await transactions.accountID()
                } catch StoreTransactionError.sessionExpired {
                    throw BillingError.sessionExpired
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw BillingError.serverUnavailable
                }
                guard let token = UUID(uuidString: accountID) else { throw BillingError.sessionExpired }
                do {
                    try await journal.discardPendingRenewals(accountToken: token)
                } catch {
                    throw BillingError.unexpected
                }
                await purchases.discardPending {
                    $0.appAccountToken == token && $0.id.hasPrefix("demo-renewal-")
                }
            }
        )
        return DemoStore(purchases: purchases, billing: billing)
    }
}
#endif
