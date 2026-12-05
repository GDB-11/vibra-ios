import Domain
import Foundation
import Testing

@testable import Store

struct TransactionRegistrarTests {
    private let repository = FakeRepository()
    private let log = FinishLog()

    private func makeRegistrar() -> TransactionRegistrar {
        TransactionRegistrar(repository: repository, ledger: IdempotencyLedger(fileURL: temporaryLedgerURL()))
    }

    @Test func finishesAnAcceptedTransaction() async {
        let result = await makeRegistrar().process(transaction("1", log: log), accountID: currentUser)

        #expect(result == .registered(Entitlements(hasActiveSubscription: false)))
        #expect(log.finished == ["1"])
        #expect(await repository.calls.first?.transaction.expiresDate == nil)
    }

    @Test func aSubscriptionSendsItsExpiration() async {
        let expires = Date(timeIntervalSince1970: 5_000)

        _ = await makeRegistrar().process(
            transaction("1", kind: .autoRenewable, expires: expires, log: log),
            accountID: currentUser
        )

        #expect(await repository.calls.first?.transaction.expiresDate == expires)
    }

    @Test func finishesADuplicateAndReloadsEntitlements() async {
        await repository.fail(with: .duplicatePurchase)

        let result = await makeRegistrar().process(transaction("1", log: log), accountID: currentUser)

        #expect(result == .registered(Entitlements(hasActiveSubscription: false)))
        #expect(log.finished == ["1"])
        #expect(await repository.entitlementReads == 1)
    }

    @Test(arguments: [
        StoreTransactionError.demoModeDisabled, .serverUnavailable, .offline, .unexpected
    ])
    func keepsTheTransactionAndReusesTheKey(error: StoreTransactionError) async {
        await repository.fail(with: error)
        let registrar = makeRegistrar()
        let purchase = transaction("1", log: log)

        let first = await registrar.process(purchase, accountID: currentUser)
        #expect(first == .retryLater)
        #expect(log.finished.isEmpty)

        _ = await registrar.process(purchase, accountID: currentUser)
        let calls = await repository.calls
        #expect(calls.count == 2)
        #expect(calls.first?.key == calls.last?.key)
        #expect(log.finished == ["1"])
    }

    @Test(arguments: [
        (StoreTransactionError.invalidRequest, StoreRejection.invalidRequest),
        (.productNotFound, .productNotFound),
        (.idempotencyKeyReused, .idempotencyKeyReused)
    ])
    func aRejectionIsNotFinishedNorResentUntilCleared(error: StoreTransactionError, reason: StoreRejection) async {
        await repository.fail(with: error)
        let registrar = makeRegistrar()
        let purchase = transaction("1", log: log)

        #expect(await registrar.process(purchase, accountID: currentUser) == .rejected(reason, isNew: true))
        #expect(await registrar.process(purchase, accountID: currentUser) == .rejected(reason, isNew: false))
        #expect(await repository.calls.count == 1)
        #expect(log.finished.isEmpty)

        await registrar.clearRejections()
        _ = await registrar.process(purchase, accountID: currentUser)
        let calls = await repository.calls
        #expect(calls.count == 2)
        #expect(calls.first?.key == calls.last?.key)
    }

    @Test func aSubscriptionWithoutExpirationIsNotSent() async {
        let result = await makeRegistrar().process(
            transaction("1", kind: .autoRenewable, log: log),
            accountID: currentUser
        )

        #expect(result == .rejected(.missingExpirationDate, isNew: true))
        #expect(await repository.calls.isEmpty)
    }

    @Test func aRevokedTransactionIsFinishedWithoutSending() async {
        let result = await makeRegistrar().process(
            transaction("1", revoked: .now, log: log),
            accountID: currentUser
        )

        #expect(result == .revoked)
        #expect(await repository.calls.isEmpty)
        #expect(log.finished == ["1"])
    }

    @Test func anotherAccountsTransactionIsLeftAlone() async {
        let result = await makeRegistrar().process(
            transaction("1", token: otherUser, log: log),
            accountID: currentUser
        )

        #expect(result == .skipped)
        #expect(await repository.calls.isEmpty)
        #expect(log.finished.isEmpty)
    }

    @Test func aTransactionWithoutAccountGoesToTheCurrentOne() async {
        _ = await makeRegistrar().process(transaction("1", token: nil, log: log), accountID: currentUser)

        #expect(await repository.calls.count == 1)
    }
}
