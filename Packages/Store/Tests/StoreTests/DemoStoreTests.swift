#if DEBUG
import Domain
import Foundation
import Observation
import Testing

@testable import Store

struct DemoStoreTests {
    private let repository = FakeRepository()
    private let catalog = FakeBillingCatalog()
    private let journalURL = temporaryLedgerURL()
    private let ledgerURL = temporaryLedgerURL()
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private let token = UUID(uuidString: currentUser)!
    private let planProduct = "vibra.plan.monthly"

    private func gateway(at date: Date? = nil) -> DemoStoreKitGateway {
        let date = date ?? now
        return DemoStoreKitGateway(
            journal: DemoTransactionJournal(fileURL: journalURL),
            repository: repository,
            catalog: catalog,
            now: { date }
        )
    }

    private func service(_ gateway: DemoStoreKitGateway) -> PurchaseService {
        PurchaseService(
            repository: repository,
            gateway: gateway,
            ledger: IdempotencyLedger(fileURL: ledgerURL),
            sleep: { _ in try await Task.sleep(for: .seconds(3_600)) }
        )
    }

    private func subscription(
        endsIn seconds: TimeInterval,
        status: SubscriptionState.Status = .active,
        cancels: Bool = false
    ) -> Entitlements {
        Entitlements(
            hasActiveSubscription: status == .active,
            subscription: SubscriptionState(
                planID: "plan-monthly",
                interval: .monthly,
                status: status,
                currentPeriodEnd: now.addingTimeInterval(seconds),
                cancelsAtPeriodEnd: cancels
            )
        )
    }

    // MARK: - Compra

    @Test func aPurchaseIsRegisteredWithoutExpirationAndFinished() async throws {
        let gateway = gateway()
        let service = service(gateway)
        await service.sessionStarted()

        _ = try await service.purchase(productID: "vibra.track.1")

        let calls = await repository.calls
        #expect(calls.map(\.transaction.productID) == ["vibra.track.1"])
        #expect(calls.first?.transaction.expiresDate == nil)
        #expect(await gateway.unfinishedTransactions().isEmpty)
        await service.sessionEnded()
    }

    @Test func theTransactionCarriesTheAccountToken() async throws {
        let result = try await gateway().purchase(productID: "vibra.album.1", accountToken: token)

        guard case .success(.verified(let transaction)) = result else {
            Issue.record("Se esperaba una compra verificada")
            return
        }
        #expect(transaction.appAccountToken == token)
        #expect(transaction.kind == .nonConsumable)
    }

    @Test func cancellingTheDialogCreatesNothing() async throws {
        let store = DemoStore.make(
            transactions: repository,
            catalog: catalog,
            journal: DemoTransactionJournal(fileURL: journalURL),
            ledger: IdempotencyLedger(fileURL: ledgerURL),
            confirm: { _ in false }
        )
        await store.purchases.sessionStarted()

        #expect(try await store.billing.purchaseTrack(sampleTrack()) == .cancelled)
        #expect(try await store.billing.purchaseAlbum(sampleAlbum()) == .cancelled)
        #expect(try await store.billing.subscribe(toPlan: "plan-monthly") == .cancelled)

        #expect(await repository.calls.isEmpty)
        #expect(try await DemoTransactionJournal(fileURL: journalURL).all().isEmpty)
        await store.purchases.sessionEnded()
    }

    // MARK: - Reintento y restauración

    @Test func aFailedRegistrationSurvivesARestartAndReusesItsKey() async throws {
        await repository.fail(with: .offline)
        let before = service(gateway())
        await before.sessionStarted()
        #expect(try await before.purchase(productID: "vibra.track.1") == .awaitingRegistration)
        await before.sessionEnded()

        let reopened = gateway()
        #expect(await reopened.unfinishedTransactions().count == 1)
        let after = service(reopened)
        await after.sessionStarted()

        let calls = await repository.calls
        #expect(calls.count == 2)
        #expect(calls.first?.transaction == calls.last?.transaction)
        #expect(calls.first?.key == calls.last?.key)
        #expect(await reopened.unfinishedTransactions().isEmpty)
        await after.sessionEnded()
    }

    @Test func buyingAgainWhilePendingDoesNotDuplicate() async throws {
        let gateway = gateway()
        _ = try await gateway.purchase(productID: "vibra.track.1", accountToken: token)
        _ = try await gateway.purchase(productID: "vibra.track.1", accountToken: token)

        #expect(await gateway.unfinishedTransactions().count == 1)
    }

    @Test func restoreResendsAFinishedPurchaseWithTheSameKey() async throws {
        let service = service(gateway())
        await service.sessionStarted()
        _ = try await service.purchase(productID: "vibra.track.1")

        _ = try await service.restorePurchases()

        let calls = await repository.calls
        #expect(calls.count == 2)
        #expect(calls.first?.key == calls.last?.key)
        await service.sessionEnded()
    }

    // MARK: - Suscripción

    @Test func aNewSubscriptionExpiresOnePeriodFromNow() async throws {
        let gateway = gateway()
        _ = try await gateway.purchase(productID: planProduct, accountToken: token)

        let records = try await gateway.journal.all()
        #expect(records.map(\.expirationDate) == [now.addingTimeInterval(DemoStoreKitGateway.period(for: .monthly))])
    }

    @Test func resubscribingBeforeTheEndStartsAfterTheCurrentPeriod() async throws {
        await repository.setEntitlements(subscription(endsIn: 200, cancels: true))
        let gateway = gateway()
        _ = try await gateway.purchase(productID: planProduct, accountToken: token)

        let records = try await gateway.journal.all()
        #expect(records.map(\.expirationDate) == [now.addingTimeInterval(200 + DemoStoreKitGateway.period(for: .monthly))])
    }

    @Test func resubscribingAfterExpiryStartsNow() async throws {
        await repository.setEntitlements(subscription(endsIn: -500, status: .expired))
        let gateway = gateway()
        _ = try await gateway.purchase(productID: planProduct, accountToken: token)

        let records = try await gateway.journal.all()
        #expect(records.map(\.expirationDate) == [now.addingTimeInterval(DemoStoreKitGateway.period(for: .monthly))])
    }

    // MARK: - Renovación

    @Test func renewsOnceWhenThePeriodIsAboutToEnd() async throws {
        await repository.setEntitlements(subscription(endsIn: 10))
        let gateway = gateway()

        await gateway.prepareTransactions(accountID: currentUser)
        await gateway.prepareTransactions(accountID: currentUser)

        let records = try await gateway.journal.all()
        #expect(records.count == 1)
        #expect(records.first?.isRenewal == true)
        #expect(records.first?.expirationDate == now.addingTimeInterval(10 + DemoStoreKitGateway.period(for: .monthly)))
    }

    @Test func aRenewalSendsTheNewExpirationToTheBackend() async {
        await repository.setEntitlements(subscription(endsIn: 10))
        let service = service(gateway())

        await service.sessionStarted()

        let calls = await repository.calls
        #expect(calls.map(\.transaction.expiresDate) == [now.addingTimeInterval(10 + DemoStoreKitGateway.period(for: .monthly))])
        await service.sessionEnded()
    }

    @Test func doesNotRenewFarFromTheEnd() async throws {
        await repository.setEntitlements(subscription(endsIn: 60))
        let gateway = gateway()
        await gateway.prepareTransactions(accountID: currentUser)
        #expect(try await gateway.journal.all().isEmpty)
    }

    @Test func doesNotRenewACancelledSubscription() async throws {
        await repository.setEntitlements(subscription(endsIn: 10, cancels: true))
        let gateway = gateway()
        await gateway.prepareTransactions(accountID: currentUser)
        #expect(try await gateway.journal.all().isEmpty)
    }

    @Test func doesNotReviveAnExpiredSubscription() async throws {
        await repository.setEntitlements(subscription(endsIn: -1, status: .expired))
        let gateway = gateway()
        await gateway.prepareTransactions(accountID: currentUser)
        #expect(try await gateway.journal.all().isEmpty)
    }

    @Test func anExpiredSubscriptionIsNotACurrentEntitlement() async throws {
        _ = try await gateway().purchase(productID: planProduct, accountToken: token)

        #expect(await gateway().currentEntitlements().count == 1)
        #expect(await gateway(at: now.addingTimeInterval(DemoStoreKitGateway.period(for: .monthly) + 1)).currentEntitlements().isEmpty)
    }

    // MARK: - Cancelación

    @Test func cancellingDropsAPendingRenewalSoItCannotUndoTheCancellation() async throws {
        await repository.setEntitlements(subscription(endsIn: 3_600))
        let journal = DemoTransactionJournal(fileURL: journalURL)
        _ = try await journal.addUnlessPending(DemoTransactionRecord(
            id: "demo-renewal-1", productID: planProduct, purchaseDate: now,
            expirationDate: now.addingTimeInterval(3_720), appAccountToken: token,
            isFinished: false, isRenewal: true
        ))
        let store = DemoStore.make(
            transactions: repository, catalog: catalog, journal: journal,
            ledger: IdempotencyLedger(fileURL: ledgerURL), confirm: { _ in true }
        )

        _ = try await store.billing.cancelSubscription()
        await store.purchases.sessionStarted()

        #expect(await repository.cancellations == 1)
        #expect(await repository.calls.isEmpty)
        #expect(try await journal.all().isEmpty)
        await store.purchases.sessionEnded()
    }

    @Test func theMonitorHasNothingToReportWhenTheBackendIsTheSource() async {
        let gateway = gateway()
        let monitor = RenewalMonitor(repository: repository, gateway: gateway, now: { [now] in now })

        await repository.setEntitlements(subscription(endsIn: 60))
        #expect(await monitor.reportCancellation(accountID: currentUser) == .nothingToReport)
        await repository.setEntitlements(subscription(endsIn: 60, cancels: true))
        #expect(await monitor.reportCancellation(accountID: currentUser) == .nothingToReport)
        #expect(await repository.cancellations == 0)
    }
}

@MainActor
struct DemoManageSubscriptionViewModelTests {
    @Observable
    @MainActor
    final class Entitled: EntitlementsProviding {
        var entitlements: Entitlements?
        var refreshes = 0
        func refresh() async { refreshes += 1 }
        func clear() {}
    }

    private actor Billing: BillingRepository {
        var current: Entitlements
        var failure: BillingError?

        init(_ current: Entitlements, failure: BillingError? = nil) {
            self.current = current
            self.failure = failure
        }

        func entitlements() async throws -> Entitlements { current }
        func plans() async throws -> [Plan] { [] }
        func purchases(cursor: String?) async throws -> Page<PurchaseRecord> { Page(items: []) }
        func subscribe(toPlan id: Plan.ID) async throws -> BillingOutcome { .completed }
        func purchaseTrack(_ track: Track) async throws -> BillingOutcome { .completed }
        func purchaseAlbum(_ album: Album) async throws -> BillingOutcome { .completed }
        func restorePurchases() async throws -> Entitlements { current }
        func cancelSubscription() async throws -> Entitlements {
            if let failure { throw failure }
            current = subscribedEntitlements(cancels: true)
            return current
        }
    }

    @Test func cancellingShowsThatItEndsAtPeriodEnd() async {
        let entitled = Entitled()
        let model = DemoManageSubscriptionViewModel(
            billing: Billing(subscribedEntitlements()), entitlements: entitled
        )
        await model.load()
        #expect(model.canCancel)

        model.requestCancellation()
        #expect(model.isConfirming)
        await model.confirmCancellation()

        #expect(model.endsAtPeriodEnd)
        #expect(!model.canCancel)
        #expect(entitled.refreshes == 1)
    }

    @Test func aFailedCancellationKeepsTheSubscriptionAndShowsTheError() async {
        let model = DemoManageSubscriptionViewModel(
            billing: Billing(subscribedEntitlements(), failure: .offline), entitlements: Entitled()
        )
        await model.load()
        await model.confirmCancellation()

        #expect(model.cancellationFailed)
        #expect(model.canCancel)
    }

    @Test func withoutASubscriptionThereIsNothingToCancel() async {
        let model = DemoManageSubscriptionViewModel(
            billing: Billing(Entitlements(hasActiveSubscription: false)), entitlements: Entitled()
        )
        await model.load()

        model.requestCancellation()
        #expect(!model.isConfirming)
    }
}
#endif
