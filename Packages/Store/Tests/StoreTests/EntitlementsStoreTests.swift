import Domain
import Foundation
import Synchronization
import Testing

@testable import Store

@MainActor
struct EntitlementsStoreTests {
    private let repository = FakeRepository()

    @Test func refreshReadsTheBackend() async {
        await repository.setEntitlements(subscribedEntitlements())
        let store = EntitlementsStore(repository: repository)
        #expect(store.entitlements == nil)

        await store.refresh()

        #expect(store.entitlements?.hasActiveSubscription == true)
    }

    @Test func aFailedRefreshKeepsWhatWasKnown() async {
        await repository.setEntitlements(subscribedEntitlements())
        let store = EntitlementsStore(repository: repository)
        await store.refresh()

        await repository.failReads(with: .offline)
        await store.refresh()

        #expect(store.entitlements?.hasActiveSubscription == true)
    }

    @Test func clearForgetsTheAccount() async {
        await repository.setEntitlements(subscribedEntitlements())
        let store = EntitlementsStore(repository: repository)
        await store.refresh()

        store.clear()

        #expect(store.entitlements == nil)
    }

    @Test func readsAgainWhenThePeriodEnds() async {
        let start = Date(timeIntervalSince1970: 1_000)
        await repository.setEntitlements(entitlements(active: true, end: start + 60))
        let delays = DelayLog()
        let gate = AsyncStream.makeStream(of: Void.self)
        let store = EntitlementsStore(repository: repository, now: { start }, sleep: { delay in
            delays.add(delay)
            for await _ in gate.stream { return }
            throw CancellationError()
        })
        await store.refresh()
        for _ in 0..<1_000 where delays.all.isEmpty { await Task.yield() }
        #expect(delays.all == [.seconds(61)])

        await repository.setEntitlements(entitlements(active: false, end: start + 60))
        gate.continuation.yield()
        for _ in 0..<10_000 where store.entitlements?.hasActiveSubscription == true { await Task.yield() }

        #expect(store.entitlements?.hasActiveSubscription == false)
        gate.continuation.finish()
    }

    @Test func withoutAccessNothingIsScheduled() async {
        await repository.setEntitlements(entitlements(active: false, end: .distantPast))
        let delays = DelayLog()
        let store = EntitlementsStore(repository: repository, now: { .now }, sleep: { delay in
            delays.add(delay)
            throw CancellationError()
        })

        await store.refresh()
        for _ in 0..<100 { await Task.yield() }

        #expect(delays.all.isEmpty)
    }

    private func entitlements(active: Bool, end: Date) -> Entitlements {
        Entitlements(
            hasActiveSubscription: active,
            subscription: SubscriptionState(
                planID: "plan",
                interval: .monthly,
                status: active ? .active : .expired,
                currentPeriodEnd: end,
                cancelsAtPeriodEnd: false
            )
        )
    }

    @Test func storeEventsUpdateTheLocks() async {
        let store = EntitlementsStore(repository: repository)
        let (events, continuation) = AsyncStream.makeStream(of: StoreEvent.self)
        store.listen(to: events)

        continuation.yield(.entitlementsChanged(subscribedEntitlements()))
        for _ in 0..<1_000 where store.entitlements == nil { await Task.yield() }

        #expect(store.entitlements?.hasActiveSubscription == true)
        continuation.finish()
    }
}

/// Registra las esperas que pide el almacén.
private final class DelayLog: Sendable {
    private let delays = Mutex<[Duration]>([])
    var all: [Duration] { delays.withLock { $0 } }
    func add(_ delay: Duration) { delays.withLock { $0.append(delay) } }
}
