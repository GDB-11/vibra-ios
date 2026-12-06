import Domain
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
