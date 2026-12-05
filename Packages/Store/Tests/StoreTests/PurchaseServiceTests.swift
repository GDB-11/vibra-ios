import Domain
import Foundation
import Testing

@testable import Store

struct PurchaseServiceTests {
    private let repository = FakeRepository()
    private let gateway = FakeGateway()
    private let log = FinishLog()

    @Test func sendsNothingWithoutSessionAndDrainsOnSignIn() async {
        let first = transaction("1", purchased: 1, log: log)
        let second = transaction("2", purchased: 2, log: log)
        gateway.update { $0.unfinished = [.verified(second), .verified(first)] }
        let service = makeService(repository, gateway)

        await service.received(.verified(first))
        #expect(await repository.calls.isEmpty)

        await service.sessionStarted()
        // De la más antigua a la más reciente.
        #expect(await repository.calls.map(\.transaction.transactionID) == ["1", "2"])
        await service.sessionEnded()
    }

    @Test func neverSendsAnUnverifiedTransaction() async {
        gateway.update { $0.unfinished = [.unverified(productID: "vibra.plan.monthly")] }
        let service = makeService(repository, gateway)

        await service.sessionStarted()

        #expect(await repository.calls.isEmpty)
        await service.sessionEnded()
    }

    @Test func stopsThePassWhenTheBackendFails() async {
        gateway.update {
            $0.unfinished = [
                .verified(transaction("1", purchased: 1, log: log)),
                .verified(transaction("2", purchased: 2, log: log))
            ]
        }
        await repository.fail(with: .serverUnavailable)
        let service = makeService(repository, gateway)

        await service.sessionStarted()
        #expect(await repository.calls.count == 1)
        #expect(log.finished.isEmpty)

        await service.appBecameActive()
        #expect(log.finished == ["1", "2"])
        await service.sessionEnded()
    }

    @Test func theKeyIsReusedAfterARestart() async {
        let url = temporaryLedgerURL()
        gateway.update { $0.unfinished = [.verified(transaction("1", log: log))] }
        await repository.fail(with: .offline)

        let before = makeService(repository, gateway, ledgerURL: url)
        await before.sessionStarted()
        await before.sessionEnded()
        let after = makeService(repository, gateway, ledgerURL: url)
        await after.sessionStarted()
        await after.sessionEnded()

        let calls = await repository.calls
        #expect(calls.count == 2)
        #expect(calls.first?.key == calls.last?.key)
    }

    @Test func buysWithTheAccountTokenAndRegisters() async throws {
        gateway.update { $0.purchase = .success(.verified(transaction("1", log: log))) }
        let service = makeService(repository, gateway)
        await service.sessionStarted()

        let outcome = try await service.purchase(productID: "vibra.track.the_new_abnormal.01")

        #expect(outcome == .completed(Entitlements(hasActiveSubscription: false)))
        #expect(gateway.snapshot.purchaseToken == UUID(uuidString: currentUser))
        #expect(log.finished == ["1"])
        await service.sessionEnded()
    }

    @Test func aPurchaseTheBackendCannotTakeYetIsKept() async throws {
        gateway.update { $0.purchase = .success(.verified(transaction("1", log: log))) }
        await repository.fail(with: .offline)
        let service = makeService(repository, gateway)
        await service.sessionStarted()

        let outcome = try await service.purchase(productID: "vibra.track.the_new_abnormal.01")
        #expect(outcome == .awaitingRegistration)
        #expect(log.finished.isEmpty)

        // Se reintenta aunque `Transaction.unfinished` no la devuelva.
        await service.appBecameActive()
        #expect(log.finished == ["1"])
        await service.sessionEnded()
    }

    @Test func purchasingNeedsASession() async {
        let service = makeService(repository, gateway)

        await #expect(throws: PurchaseError.sessionRequired) {
            try await service.purchase(productID: "vibra.plan.monthly")
        }
    }

    @Test func restoreSendsWhatTheStoreStillGrants() async throws {
        let service = makeService(repository, gateway)
        await service.sessionStarted()
        gateway.update { $0.current = [.verified(transaction("1", log: log))] }

        _ = try await service.restorePurchases()

        #expect(gateway.snapshot.syncs == 1)
        #expect(await repository.calls.map(\.transaction.transactionID) == ["1"])
        await service.sessionEnded()
    }

    @Test func anIncompleteRestoreIsReported() async {
        let service = makeService(repository, gateway)
        await service.sessionStarted()
        gateway.update { $0.current = [.verified(transaction("1", log: log))] }
        await repository.fail(with: .serverUnavailable)

        await #expect(throws: PurchaseError.restoreIncomplete) {
            try await service.restorePurchases()
        }
        await service.sessionEnded()
    }

    @Test func aRejectionIsAnnouncedOnce() async {
        gateway.update { $0.unfinished = [.verified(transaction("1", log: log))] }
        await repository.fail(with: .productNotFound)
        let service = makeService(repository, gateway)
        let events = await service.events()

        await service.sessionStarted()
        await service.appBecameActive()

        var iterator = events.makeAsyncIterator()
        let event = await iterator.next()
        #expect(event == .transactionRejected(
            productID: "vibra.track.the_new_abnormal.01",
            reason: .productNotFound
        ))
        #expect(await repository.calls.count == 1)
        await service.sessionEnded()
    }
}
