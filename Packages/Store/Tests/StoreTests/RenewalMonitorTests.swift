import Domain
import Foundation
import Testing

@testable import Store

struct RenewalMonitorTests {
    private let repository = FakeRepository()
    private let gateway = FakeGateway()

    private func check() async -> RenewalCheck {
        await RenewalMonitor(repository: repository, gateway: gateway, now: { Date(timeIntervalSince1970: 100) })
            .reportCancellation(accountID: currentUser)
    }

    private func renewal(on: Bool = false, expires: TimeInterval = 200, token: String? = currentUser) {
        gateway.update {
            $0.snapshots = [RenewalSnapshot(
                willAutoRenew: on,
                expirationDate: Date(timeIntervalSince1970: expires),
                appAccountToken: token.flatMap { UUID(uuidString: $0) }
            )]
        }
    }

    @Test func reportsACancellationOnlyOnce() async {
        await repository.setEntitlements(subscribedEntitlements())
        renewal()

        #expect(await check() == .reported(subscribedEntitlements(cancels: true)))
        #expect(await check() == .nothingToReport)
        #expect(await repository.cancellations == 1)
    }

    @Test(arguments: [(true, 200.0, currentUser), (false, 50.0, currentUser), (false, 200.0, otherUser)])
    func ignoresRenewalOnExpiredOrForeign(on: Bool, expires: TimeInterval, token: String) async {
        await repository.setEntitlements(subscribedEntitlements())
        renewal(on: on, expires: expires, token: token)

        #expect(await check() == .nothingToReport)
        #expect(await repository.cancellations == 0)
    }

    @Test func doesNothingIfTheBackendHasNoActiveSubscription() async {
        renewal()

        #expect(await check() == .nothingToReport)
        #expect(await repository.cancellations == 0)
    }

    @Test func aMissingSubscriptionReloadsEntitlements() async {
        await repository.setEntitlements(subscribedEntitlements())
        await repository.failCancellation(with: .noActiveSubscription)
        renewal()

        #expect(await check() == .reported(subscribedEntitlements()))
        #expect(await repository.entitlementReads == 2)
    }

    @Test func aServerFailureIsRetried() async {
        await repository.setEntitlements(subscribedEntitlements())
        await repository.failCancellation(with: .serverUnavailable)
        renewal()

        #expect(await check() == .retryLater)
    }
}
