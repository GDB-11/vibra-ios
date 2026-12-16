#if DEBUG
import Domain
import Foundation

/// `StoreKitGateway` simulado, para la `.app` de Run.cloud, donde no se aplica `Vibra.storekit` (VIBR2-1243).
///
/// Solo fabrica transacciones. Las envía `PurchaseService`, igual que las reales, y el estado de la
/// suscripción se lee siempre del backend.
struct DemoStoreKitGateway: StoreKitGateway {
    /// Duración de los periodos simulados: 30 días y 1 año (365 días).
    static func period(for interval: Plan.Interval) -> TimeInterval {
        switch interval {
        case .monthly: 30 * 24 * 60 * 60
        case .annual: 365 * 24 * 60 * 60
        }
    }

    /// Con cuánta antelación se crea la renovación.
    static let renewalLead: TimeInterval = 15

    let journal: DemoTransactionJournal
    let repository: any StoreTransactionRepository
    let catalog: any BillingCatalogRepository
    var now: @Sendable () -> Date = { .now }

    func products(ids: [String]) async throws -> [StoreProduct] {
        // El diálogo simulado toma nombre y precio del catálogo (`DemoBillingRepository`).
        ids.map { StoreProduct(id: $0, displayName: $0, displayPrice: "") }
    }

    /// La confirmación ya ocurrió en `DemoBillingRepository`.
    func purchase(productID: String, accountToken: UUID) async throws -> GatewayPurchase {
        var expiration: Date?
        if let plan = try await catalog.plans().first(where: { $0.storeProductID == productID }) {
            // El backend solo alarga una suscripción si la fecha nueva es posterior a la guardada,
            // así que el periodo empieza donde acaba el vigente, aunque esté cancelado.
            var start = wholeSecondsNow()
            if let subscription = try await repository.entitlements().subscription,
               subscription.status == .active {
                start = max(start, subscription.currentPeriodEnd)
            }
            expiration = Self.wholeSeconds(start.addingTimeInterval(Self.period(for: plan.interval)), rounding: .up)
        }

        let record = try await journal.addUnlessPending(DemoTransactionRecord(
            id: "demo-\(UUID().uuidString.lowercased())",
            productID: productID,
            purchaseDate: wholeSecondsNow(),
            expirationDate: expiration,
            appAccountToken: accountToken,
            isFinished: false,
            isRenewal: false
        ))
        return .success(verification(record))
    }

    /// Crea la renovación si la suscripción del backend está por acabar y sigue renovándose.
    /// Una suscripción que caducó con la app cerrada no se reactiva.
    func prepareTransactions(accountID: String) async {
        guard let token = UUID(uuidString: accountID),
              let subscription = try? await repository.entitlements().subscription,
              subscription.status == .active,
              !subscription.cancelsAtPeriodEnd
        else { return }

        let remaining = subscription.currentPeriodEnd.timeIntervalSince(now())
        guard remaining > 0, remaining <= Self.renewalLead else { return }

        do {
            guard let productID = try await catalog.plans()
                .first(where: { $0.id == subscription.planID })?.storeProductID
            else { return }
            let expiration = Self.wholeSeconds(
                subscription.currentPeriodEnd.addingTimeInterval(Self.period(for: subscription.interval)),
                rounding: .up
            )
            _ = try await journal.addUnlessPending(DemoTransactionRecord(
                id: "demo-renewal-\(UUID().uuidString.lowercased())",
                productID: productID,
                purchaseDate: wholeSecondsNow(),
                expirationDate: expiration,
                appAccountToken: token,
                isFinished: false,
                isRenewal: true
            ))
        } catch {
            storeLogger.notice("Demo: no se pudo preparar la renovación; se reintentará")
        }
    }

    /// No hay nada externo que avise: las renovaciones se crean en `prepareTransactions`.
    func transactionUpdates() -> AsyncStream<StoreVerification> {
        AsyncStream { $0.finish() }
    }

    func renewalChanges() -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    func unfinishedTransactions() async -> [StoreVerification] {
        await records().filter { !$0.isFinished }.map(verification)
    }

    func currentEntitlements() async -> [StoreVerification] {
        let current = now()
        return await records()
            .filter { record in record.expirationDate.map { $0 > current } ?? true }
            .map(verification)
    }

    /// Para `RenewalMonitor`. La renovación automática es la que diga el backend: aquí no hay
    /// una hoja de Apple que pueda desactivarla por su cuenta.
    func renewalSnapshots() async -> [RenewalSnapshot] {
        guard let subscription = try? await repository.entitlements().subscription,
              subscription.status == .active
        else { return [] }
        return [RenewalSnapshot(
            willAutoRenew: !subscription.cancelsAtPeriodEnd,
            expirationDate: subscription.currentPeriodEnd,
            appAccountToken: nil
        )]
    }

    func sync() async throws {}

    private func records() async -> [DemoTransactionRecord] {
        do {
            return try await journal.all()
        } catch {
            storeLogger.error("Demo: no se pudieron leer las transacciones guardadas")
            return []
        }
    }

    private func verification(_ record: DemoTransactionRecord) -> StoreVerification {
        let journal = journal
        return .verified(StoreTransaction(
            id: record.id,
            productID: record.productID,
            kind: record.expirationDate == nil ? .nonConsumable : .autoRenewable,
            purchaseDate: record.purchaseDate,
            expirationDate: record.expirationDate,
            revocationDate: nil,
            appAccountToken: record.appAccountToken,
            finish: { await journal.finish(id: record.id) }
        ))
    }

    private func wholeSecondsNow() -> Date {
        Self.wholeSeconds(now(), rounding: .down)
    }

    private static func wholeSeconds(_ date: Date, rounding: FloatingPointRoundingRule) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(rounding))
    }
}
#endif
