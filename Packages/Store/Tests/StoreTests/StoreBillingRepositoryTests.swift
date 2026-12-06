import Domain
import Foundation
import Testing

@testable import Store

struct StoreBillingRepositoryTests {
    private let repository = FakeRepository()
    private let gateway = FakeGateway()
    private let log = FinishLog()

    private func makeBilling() async -> (StoreBillingRepository, PurchaseService) {
        let service = makeService(repository, gateway)
        await service.sessionStarted()
        let billing = StoreBillingRepository(
            purchases: service,
            transactions: repository,
            catalog: FakeBillingCatalog()
        )
        return (billing, service)
    }

    @Test func aCancelledSheetIsNotAnError() async throws {
        let (billing, service) = await makeBilling()
        gateway.update { $0.purchase = .cancelled }

        #expect(try await billing.purchaseTrack(sampleTrack()) == .cancelled)
        await service.sessionEnded()
    }

    @Test func aPendingPurchaseIsReported() async throws {
        let (billing, service) = await makeBilling()
        gateway.update { $0.purchase = .pending }

        #expect(try await billing.purchaseAlbum(sampleAlbum()) == .pendingApproval)
        await service.sessionEnded()
    }

    @Test func aRegisteredPurchaseCompletes() async throws {
        let (billing, service) = await makeBilling()
        gateway.update { $0.purchase = .success(.verified(transaction("9", log: log))) }

        #expect(try await billing.purchaseTrack(sampleTrack()) == .completed)
        #expect(await repository.calls.count == 1)
        await service.sessionEnded()
    }

    @Test func aTransactionTheBackendCannotTakeYetWaits() async throws {
        let (billing, service) = await makeBilling()
        gateway.update { $0.purchase = .success(.verified(transaction("9", log: log))) }
        await repository.fail(with: .serverUnavailable)

        #expect(try await billing.purchaseTrack(sampleTrack()) == .awaitingRegistration)
        await service.sessionEnded()
    }

    @Test func aRejectedTransactionIsAnError() async {
        let (billing, service) = await makeBilling()
        gateway.update { $0.purchase = .success(.verified(transaction("9", log: log))) }
        await repository.fail(with: .productNotFound)

        await #expect(throws: BillingError.rejected) { try await billing.purchaseTrack(sampleTrack()) }
        await service.sessionEnded()
    }

    @Test func ownedContentIsNeverSentToTheStore() async {
        let (billing, service) = await makeBilling()
        await repository.setEntitlements(Entitlements(hasActiveSubscription: false, purchasedAlbumIDs: ["album-1"]))

        // La pista pertenece a un álbum comprado; el álbum ya es suyo.
        await #expect(throws: BillingError.alreadyOwned) { try await billing.purchaseTrack(sampleTrack()) }
        await #expect(throws: BillingError.alreadyOwned) { try await billing.purchaseAlbum(sampleAlbum()) }
        #expect(gateway.snapshot.purchaseToken == nil)
        await service.sessionEnded()
    }

    @Test func anActiveSubscriptionCannotBeBoughtAgain() async {
        let (billing, service) = await makeBilling()
        await repository.setEntitlements(subscribedEntitlements())

        await #expect(throws: BillingError.alreadyOwned) { try await billing.subscribe(toPlan: "plan-monthly") }
        #expect(gateway.snapshot.purchaseToken == nil)
        await service.sessionEnded()
    }

    @Test func aCanceledSubscriptionCanBeBoughtAgain() async throws {
        let (billing, service) = await makeBilling()
        await repository.setEntitlements(subscribedEntitlements(cancels: true))
        gateway.update { $0.purchase = .cancelled }

        #expect(try await billing.subscribe(toPlan: "plan-monthly") == .cancelled)
        await service.sessionEnded()
    }

    @Test func aMissingProductIsReported() async {
        let (billing, service) = await makeBilling()

        await #expect(throws: BillingError.productUnavailable) { try await billing.subscribe(toPlan: "plan-no-product") }
        await #expect(throws: BillingError.productUnavailable) { try await billing.subscribe(toPlan: "unknown") }
        await #expect(throws: BillingError.productUnavailable) {
            try await billing.purchaseTrack(sampleTrack(productID: nil))
        }
        await service.sessionEnded()
    }

    @Test func buyingWithoutSessionIsReported() async {
        let service = makeService(repository, gateway)
        let billing = StoreBillingRepository(purchases: service, transactions: repository, catalog: FakeBillingCatalog())

        await #expect(throws: BillingError.sessionExpired) { try await billing.purchaseTrack(sampleTrack()) }
    }

    @Test func cancelsTheSubscriptionAndReportsMissingOnes() async throws {
        let (billing, service) = await makeBilling()

        let entitlements = try await billing.cancelSubscription()
        #expect(entitlements.subscription?.cancelsAtPeriodEnd == true)

        await repository.failCancellation(with: .noActiveSubscription)
        await #expect(throws: BillingError.noActiveSubscription) { try await billing.cancelSubscription() }
        await service.sessionEnded()
    }

    @Test func offlineReadsAreMapped() async {
        let (billing, service) = await makeBilling()
        await repository.failReads(with: .offline)

        await #expect(throws: BillingError.offline) { try await billing.entitlements() }
        await service.sessionEnded()
    }
}
