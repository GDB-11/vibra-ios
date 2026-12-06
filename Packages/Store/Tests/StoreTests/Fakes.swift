import Domain
import Foundation
import Synchronization

@testable import Store

let currentUser = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
let otherUser = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"

/// Registra qué transacciones se finalizaron.
final class FinishLog: Sendable {
    private let ids = Mutex<[String]>([])
    var finished: [String] { ids.withLock { $0 } }
    func add(_ id: String) { ids.withLock { $0.append(id) } }
}

func transaction(
    _ id: String,
    kind: StoreTransaction.Kind = .nonConsumable,
    purchased: TimeInterval = 1_000,
    expires: Date? = nil,
    revoked: Date? = nil,
    token: String? = currentUser,
    log: FinishLog
) -> StoreTransaction {
    StoreTransaction(
        id: id,
        productID: kind == .autoRenewable ? "vibra.plan.monthly" : "vibra.track.the_new_abnormal.01",
        kind: kind,
        purchaseDate: Date(timeIntervalSince1970: purchased),
        expirationDate: expires,
        revocationDate: revoked,
        appAccountToken: token.flatMap { UUID(uuidString: $0) },
        finish: { log.add(id) }
    )
}

actor FakeRepository: StoreTransactionRepository {
    struct Call: Sendable {
        let transaction: StoreTransactionRegistration
        let key: UUID
    }

    private(set) var calls: [Call] = []
    private(set) var cancellations = 0
    private(set) var entitlementReads = 0
    /// Fallos que devuelven los siguientes registros, en orden. Sin fallos, se acepta.
    private var failures: [StoreTransactionError] = []
    private var current = Entitlements(hasActiveSubscription: false)
    private var account = currentUser
    private var cancelFailure: StoreTransactionError?
    private var readFailure: StoreTransactionError?

    func fail(with errors: StoreTransactionError...) { failures = errors }
    func setEntitlements(_ entitlements: Entitlements) { current = entitlements }
    func setAccount(_ id: String) { account = id }
    func failCancellation(with error: StoreTransactionError) { cancelFailure = error }
    func failReads(with error: StoreTransactionError?) { readFailure = error }

    func accountID() async throws -> String { account }

    func register(_ transaction: StoreTransactionRegistration, idempotencyKey: UUID) async throws -> Entitlements {
        calls.append(Call(transaction: transaction, key: idempotencyKey))
        if !failures.isEmpty { throw failures.removeFirst() }
        return current
    }

    func entitlements() async throws -> Entitlements {
        entitlementReads += 1
        if let readFailure { throw readFailure }
        return current
    }

    func cancelSubscription() async throws -> Entitlements {
        cancellations += 1
        if let cancelFailure { throw cancelFailure }
        current = subscribedEntitlements(cancels: true)
        return current
    }
}

func subscribedEntitlements(cancels: Bool = false) -> Entitlements {
    Entitlements(
        hasActiveSubscription: true,
        subscription: SubscriptionState(
            planID: "33333333-3333-4333-8333-333333333333",
            interval: .monthly,
            status: .active,
            currentPeriodEnd: .distantFuture,
            cancelsAtPeriodEnd: cancels
        )
    )
}

final class FakeGateway: StoreKitGateway {
    struct State: Sendable {
        var unfinished: [StoreVerification] = []
        var current: [StoreVerification] = []
        var snapshots: [RenewalSnapshot] = []
        var purchase = GatewayPurchase.cancelled
        var purchaseToken: UUID?
        var syncs = 0
    }

    private let state = Mutex(State())

    var snapshot: State { state.withLock { $0 } }
    func update(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }

    func products(ids: [String]) async throws -> [StoreProduct] { [] }

    func purchase(productID: String, accountToken: UUID) async throws -> GatewayPurchase {
        state.withLock {
            $0.purchaseToken = accountToken
            return $0.purchase
        }
    }

    func transactionUpdates() -> AsyncStream<StoreVerification> { AsyncStream { $0.finish() } }
    func renewalChanges() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func unfinishedTransactions() async -> [StoreVerification] { snapshot.unfinished }
    func currentEntitlements() async -> [StoreVerification] { snapshot.current }
    func renewalSnapshots() async -> [RenewalSnapshot] { snapshot.snapshots }
    func sync() async throws { state.withLock { $0.syncs += 1 } }
}

func temporaryLedgerURL() -> URL {
    URL.temporaryDirectory.appending(path: "vibra tests/\(UUID().uuidString).json")
}

/// Servicio con dobles. Los reintentos esperan hasta que la prueba termine.
func makeService(
    _ repository: FakeRepository,
    _ gateway: FakeGateway,
    ledgerURL: URL = temporaryLedgerURL()
) -> PurchaseService {
    PurchaseService(
        repository: repository,
        gateway: gateway,
        ledger: IdempotencyLedger(fileURL: ledgerURL),
        sleep: { _ in try await Task.sleep(for: .seconds(3_600)) }
    )
}

actor FakeBillingCatalog: BillingCatalogRepository {
    var catalogPlans: [Plan] = [
        Plan(id: "plan-monthly", interval: .monthly, price: Money(cents: 999, currencyCode: "USD"),
             storeProductID: "vibra.plan.monthly"),
        Plan(id: "plan-no-product", interval: .annual, price: Money(cents: 8999, currencyCode: "USD"))
    ]

    func plans() async throws -> [Plan] { catalogPlans }
    func purchases(cursor: String?) async throws -> Page<PurchaseRecord> { Page(items: []) }
}

func sampleTrack(id: String = "track-1", albumID: String = "album-1", productID: String? = "vibra.track.1") -> Track {
    Track(
        id: id, title: "Song", albumID: albumID, albumTitle: "Album", artistName: "Artist", number: 1,
        durationSeconds: 200, price: Money(cents: 199, currencyCode: "USD"), storeProductID: productID,
        isLocked: true, artworkHue: 10
    )
}

func sampleAlbum(id: String = "album-1", productID: String? = "vibra.album.1") -> Album {
    Album(
        id: id, title: "Album", artistID: "artist", artistName: "Artist", year: 2020, trackCount: 10,
        price: Money(cents: 1299, currencyCode: "USD"), storeProductID: productID, isLocked: true,
        artworkHue: 10
    )
}
