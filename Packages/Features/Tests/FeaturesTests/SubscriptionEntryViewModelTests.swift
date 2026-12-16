import Domain
import Foundation
import Observation
import Testing

import SubscriptionFeature

private func entitlements(
    status: SubscriptionState.Status,
    cancels: Bool = false
) -> Entitlements {
    Entitlements(
        hasActiveSubscription: status == .active,
        subscription: SubscriptionState(
            planID: "plan",
            interval: .monthly,
            status: status,
            currentPeriodEnd: Date(timeIntervalSince1970: 1_800_000_000),
            cancelsAtPeriodEnd: cancels
        )
    )
}

@Observable
@MainActor
private final class StubEntitlements: EntitlementsProviding {
    var entitlements: Entitlements?
    /// Lo que entrega el próximo `refresh()`; `nil` imita un fallo de red.
    var next: Entitlements?
    private(set) var refreshes = 0

    init(_ entitlements: Entitlements? = nil) { self.entitlements = entitlements }

    func refresh() async {
        refreshes += 1
        if let next { entitlements = next }
    }

    func clear() { entitlements = nil }
}

private let cases: [(Entitlements, SubscriptionEntryViewModel.Destination)] = [
    (Entitlements(hasActiveSubscription: false), .paywall),
    (entitlements(status: .active), .status),
    (entitlements(status: .active, cancels: true), .status),
    (entitlements(status: .canceled, cancels: true), .paywall),
    (entitlements(status: .expired), .paywall),
    (entitlements(status: .pastDue), .paywall)
]

@MainActor
struct SubscriptionEntryViewModelTests {
    @Test(arguments: cases)
    func knownEntitlementsDecideTheDestination(
        current: Entitlements,
        expected: SubscriptionEntryViewModel.Destination
    ) {
        let viewModel = SubscriptionEntryViewModel(entitlements: StubEntitlements(current))

        #expect(viewModel.destination == expected)
    }

    @Test(arguments: cases)
    func unknownEntitlementsAreLoadedBeforeDeciding(
        loaded: Entitlements,
        expected: SubscriptionEntryViewModel.Destination
    ) async {
        let stub = StubEntitlements()
        let viewModel = SubscriptionEntryViewModel(entitlements: stub)
        #expect(viewModel.destination == .loading)

        stub.next = loaded
        await viewModel.load()

        #expect(viewModel.destination == expected)
    }

    @Test func aFailedLoadShowsARetryInsteadOfThePaywall() async {
        let stub = StubEntitlements()
        let viewModel = SubscriptionEntryViewModel(entitlements: stub)

        await viewModel.load()
        #expect(viewModel.destination == .failed)

        stub.next = entitlements(status: .active)
        await viewModel.load()
        #expect(viewModel.destination == .status)
    }

    @Test func entitlementsArrivingFromElsewhereResolveAFailure() async {
        let stub = StubEntitlements()
        let viewModel = SubscriptionEntryViewModel(entitlements: stub)
        await viewModel.load()

        stub.entitlements = entitlements(status: .active)
        viewModel.resolve()

        #expect(viewModel.destination == .status)
    }

    @Test func expiringKeepsTheStatusScreenUntilPlansAreRequested() {
        let stub = StubEntitlements(entitlements(status: .active))
        let viewModel = SubscriptionEntryViewModel(entitlements: stub)

        viewModel.showPlans()
        #expect(viewModel.destination == .status)

        stub.entitlements = entitlements(status: .expired)
        viewModel.resolve()
        #expect(viewModel.destination == .status)
        #expect(viewModel.currentEntitlements?.subscription?.status == .expired)

        viewModel.showPlans()
        #expect(viewModel.destination == .paywall)
    }

    @Test func subscribingDoesNotSwapThePaywallWhileItCloses() {
        let stub = StubEntitlements(Entitlements(hasActiveSubscription: false))
        let viewModel = SubscriptionEntryViewModel(entitlements: stub)

        stub.entitlements = entitlements(status: .active)
        viewModel.resolve()

        #expect(viewModel.destination == .paywall)
    }

    @Test func knownEntitlementsAreNotReloaded() async {
        let stub = StubEntitlements(entitlements(status: .active))
        let viewModel = SubscriptionEntryViewModel(entitlements: stub)

        await viewModel.load()

        #expect(stub.refreshes == 0)
    }
}
