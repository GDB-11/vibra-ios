import Domain
import Foundation
import Observation
import Testing

import HomeFeature
import SettingsFeature
import SubscriptionFeature

private let owned = Entitlements(hasActiveSubscription: false, purchasedTrackIDs: ["track-1"])

private func subscription(
    status: SubscriptionState.Status = .active,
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

private func lockedTrack(id: String = "track-1") -> Track {
    Track(
        id: id, title: "Canción", albumID: "album-1", albumTitle: "Álbum", artistName: "Artista", number: 1,
        durationSeconds: 200, price: Money(cents: 199, currencyCode: "USD"), storeProductID: "vibra.track.1",
        isLocked: true, artworkHue: 10
    )
}

private func lockedAlbum() -> Album {
    Album(
        id: "album-1", title: "Álbum", artistID: "artist", artistName: "Artista", year: 2020, trackCount: 10,
        price: Money(cents: 1299, currencyCode: "USD"), storeProductID: "vibra.album.1", isLocked: true,
        artworkHue: 10
    )
}

/// Billing configurable que recuerda lo que se le pidió.
private actor StubBilling: BillingRepository {
    var outcome: Result<BillingOutcome, BillingError> = .success(.completed)
    var restore: Result<Entitlements, BillingError> = .success(Entitlements(hasActiveSubscription: false))
    var cancel: Result<Entitlements, BillingError> = .success(subscription(cancels: true))
    var current = Entitlements(hasActiveSubscription: false)
    var pages: [String?: Page<PurchaseRecord>] = [:]
    var purchasesFailure: BillingError?
    private(set) var purchaseCalls = 0
    private(set) var subscribedPlans: [String] = []

    func setOutcome(_ value: Result<BillingOutcome, BillingError>) { outcome = value }
    func setRestore(_ value: Result<Entitlements, BillingError>) { restore = value }
    func setCancel(_ value: Result<Entitlements, BillingError>) { cancel = value }
    func setCurrent(_ value: Entitlements) { current = value }
    func setPages(_ value: [String?: Page<PurchaseRecord>]) { pages = value }
    func failPurchases(_ error: BillingError?) { purchasesFailure = error }

    func entitlements() async throws -> Entitlements { current }
    func plans() async throws -> [Plan] { SampleData.plans }

    func purchases(cursor: String?) async throws -> Page<PurchaseRecord> {
        if let purchasesFailure { throw purchasesFailure }
        return pages[cursor] ?? Page(items: [])
    }

    func subscribe(toPlan id: Plan.ID) async throws -> BillingOutcome {
        subscribedPlans.append(id)
        return try await buy()
    }

    func purchaseTrack(_ track: Track) async throws -> BillingOutcome { try await buy() }
    func purchaseAlbum(_ album: Album) async throws -> BillingOutcome { try await buy() }
    func restorePurchases() async throws -> Entitlements { try restore.get() }
    func cancelSubscription() async throws -> Entitlements { try cancel.get() }

    private func buy() async throws -> BillingOutcome {
        purchaseCalls += 1
        // Deja pasar a otras tareas para que dos toques seguidos coincidan.
        for _ in 0..<10 { await Task.yield() }
        return try outcome.get()
    }
}

@Observable
@MainActor
private final class SpyEntitlements: EntitlementsProviding {
    var entitlements: Entitlements?
    private(set) var refreshes = 0

    init(_ entitlements: Entitlements? = nil) { self.entitlements = entitlements }

    func refresh() async { refreshes += 1 }
    func clear() { entitlements = nil }
}

private let subscriptionCases: [(SubscriptionState.Status, Bool, String)] = [
    (.active, false, "Premium"),
    (.active, true, "Premium · cancelada"),
    (.pastDue, false, "Pago pendiente"),
    (.canceled, true, "Cancelada"),
    (.expired, false, "Caducada")
]

private let userPurchase = PurchaseRecord(
    id: "p1", itemType: .album, itemID: "album-1",
    price: Money(cents: 1299, currencyCode: "USD"), purchasedAt: Date(timeIntervalSince1970: 1_700_000_000)
)

@MainActor
struct BillingViewModelTests {
    private let billing = StubBilling()
    private let spy = SpyEntitlements()

    // MARK: - Compras

    @Test func aCompletedPurchaseClosesTheSheetAndRefreshesTheLocks() async {
        let viewModel = AlbumPurchaseViewModel(album: lockedAlbum(), billing: billing, entitlements: spy)

        let didClose = await viewModel.buyAlbum()

        #expect(didClose)
        #expect(viewModel.notice == nil)
        #expect(spy.refreshes == 1)
    }

    @Test func aCancelledPurchaseKeepsTheSheetWithAQuietNotice() async {
        await billing.setOutcome(.success(.cancelled))
        let viewModel = LockedContentViewModel(track: lockedTrack(), billing: billing, entitlements: spy)

        let didClose = await viewModel.buyTrack()

        #expect(!didClose)
        #expect(viewModel.notice?.kind == .info)
        #expect(spy.refreshes == 0)
    }

    @Test(arguments: [BillingOutcome.pendingApproval, .awaitingRegistration])
    func waitingPurchasesAreExplained(outcome: BillingOutcome) async {
        await billing.setOutcome(.success(outcome))
        let viewModel = AlbumPurchaseViewModel(album: lockedAlbum(), billing: billing, entitlements: spy)

        let didClose = await viewModel.buyAlbum()

        #expect(!didClose)
        #expect(viewModel.notice?.kind == .info)
    }

    @Test func aDoublePurchaseIsShownAndTheLocksAreRefreshed() async {
        await billing.setOutcome(.failure(.alreadyOwned))
        let viewModel = LockedContentViewModel(track: lockedTrack(), billing: billing, entitlements: spy)

        let didClose = await viewModel.buyTrack()

        #expect(!didClose)
        #expect(viewModel.notice == BillingNotice(error: .alreadyOwned))
        #expect(spy.refreshes == 1)
    }

    @Test(arguments: [BillingError.offline, .serverUnavailable, .rejected, .productUnavailable, .unexpected])
    func purchaseErrorsAreShown(error: BillingError) async {
        await billing.setOutcome(.failure(error))
        let viewModel = AlbumPurchaseViewModel(album: lockedAlbum(), billing: billing, entitlements: spy)

        let didClose = await viewModel.buyAlbum()

        #expect(!didClose)
        #expect(viewModel.notice?.kind == .error)
        #expect(viewModel.notice?.text.isEmpty == false)
        #expect(!viewModel.isPurchasing)
    }

    @Test func aSecondTapWhileBuyingIsIgnored() async {
        let viewModel = LockedContentViewModel(track: lockedTrack(), billing: billing, entitlements: spy)

        async let first = viewModel.buyTrack()
        async let second = viewModel.buyTrack()
        let results = await [first, second]

        #expect(results.filter { $0 }.count == 1)
        #expect(await billing.purchaseCalls == 1)
    }

    @Test func subscribesToTheSelectedPlan() async throws {
        let viewModel = PaywallViewModel(billing: billing, entitlements: spy)
        await viewModel.load()
        viewModel.selectedPlan = .monthly

        let didClose = await viewModel.subscribe()

        let monthly = try #require(SampleData.plans.first { $0.interval == .monthly })
        #expect(didClose)
        #expect(await billing.subscribedPlans == [monthly.id])
    }

    @Test func subscribingWithoutPlansDoesNothing() async {
        let viewModel = PaywallViewModel(billing: billing, entitlements: spy)

        #expect(await viewModel.subscribe() == false)
        #expect(await billing.purchaseCalls == 0)
    }

    @Test func restoringTellsWhatHappened() async {
        let viewModel = PaywallViewModel(billing: billing, entitlements: spy)

        await viewModel.restorePurchases()
        #expect(viewModel.notice?.kind == .info)
        let nothing = viewModel.notice

        await billing.setRestore(.success(owned))
        await viewModel.restorePurchases()
        #expect(viewModel.notice != nothing)
        #expect(spy.refreshes == 2)

        await billing.setRestore(.failure(.offline))
        await viewModel.restorePurchases()
        #expect(viewModel.notice == BillingNotice(error: .offline))
    }

    // MARK: - Candados

    @Test func theLocksComeFromTheBackendNotFromTheEntitlements() async throws {
        let repository = ChangingCatalogRepository()
        let viewModel = HomeViewModel(
            catalog: repository,
            tracks: SampleTrackListRepository(),
            billing: SampleBillingRepository(),
            entitlements: spy
        )
        await viewModel.load()
        #expect(lockedFlags(viewModel) == [true])

        // Los derechos por sí solos no abren nada: hace falta que el backend lo diga al recargar.
        spy.entitlements = owned
        #expect(lockedFlags(viewModel) == [true])
        #expect(viewModel.currentEntitlements == owned)

        await repository.unlock()
        await viewModel.load()
        #expect(lockedFlags(viewModel) == [false])
    }

    private func lockedFlags(_ viewModel: HomeViewModel) -> [Bool] {
        viewModel.shelf(.newReleases).items.compactMap { item in
            if case .album(let album) = item { album.isLocked } else { nil }
        }
    }

    // MARK: - Cuenta

    @Test(arguments: subscriptionCases)
    func accountShowsEachSubscriptionState(status: SubscriptionState.Status, cancels: Bool, title: String) async {
        await billing.setCurrent(subscription(status: status, cancels: cancels))
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: billing)

        await viewModel.load()

        #expect(viewModel.subscriptionSummary.title == title)
        #expect(viewModel.subscriptionSummary.detail != nil)
    }

    @Test func accountWithoutSubscriptionIsFree() async {
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: billing)

        await viewModel.load()

        #expect(viewModel.subscriptionSummary == SubscriptionSummary(title: "Gratis", detail: nil))
        #expect(!viewModel.canCancelSubscription)
    }

    @Test func onlyAnActiveRenewingSubscriptionCanBeCanceled() async {
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: billing)
        await billing.setCurrent(subscription())
        await viewModel.load()
        #expect(viewModel.canCancelSubscription)

        await billing.setCurrent(subscription(cancels: true))
        await viewModel.load()
        #expect(!viewModel.canCancelSubscription)
    }

    @Test func cancelingUpdatesTheAccountAndTheLocks() async {
        await billing.setCurrent(subscription())
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: billing, entitlements: spy)
        await viewModel.load()

        await viewModel.cancelSubscription()

        #expect(viewModel.state.value?.entitlements.subscription?.cancelsAtPeriodEnd == true)
        #expect(viewModel.notice?.kind == .info)
        #expect(spy.refreshes == 1)
        #expect(!viewModel.isCancelling)
    }

    @Test func aFailedCancellationIsShownAndKeepsTheSubscription() async {
        await billing.setCurrent(subscription())
        await billing.setCancel(.failure(.offline))
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: billing)
        await viewModel.load()

        await viewModel.cancelSubscription()

        #expect(viewModel.notice == BillingNotice(error: .offline))
        #expect(viewModel.canCancelSubscription)
    }

    @Test func accountPagesThroughThePurchases() async {
        let second = PurchaseRecord(
            id: "p2", itemType: .track, itemID: "track-1",
            price: Money(cents: 199, currencyCode: "USD"), purchasedAt: Date(timeIntervalSince1970: 1_600_000_000)
        )
        await billing.setPages([nil: Page(items: [userPurchase], nextCursor: "abc"), "abc": Page(items: [second])])
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: billing)

        await viewModel.load()
        #expect(viewModel.purchases.map(\.id) == ["p1"])
        #expect(viewModel.purchasesCursor == "abc")

        await viewModel.loadMorePurchases()
        #expect(viewModel.purchases.map(\.id) == ["p1", "p2"])
        #expect(viewModel.purchasesCursor == nil)
    }

    @Test func aFailedPurchaseListDoesNotBreakTheAccount() async {
        await billing.failPurchases(.offline)
        let viewModel = AccountViewModel(auth: SampleAuthRepository(), billing: billing)

        await viewModel.load()

        #expect(viewModel.state.value != nil)
        #expect(viewModel.purchasesFailed)
    }
}

/// Un catálogo cuyo álbum pasa a estar desbloqueado, como tras una compra.
private actor ChangingCatalogState {
    var isLocked = true
    func unlock() { isLocked = false }
}

private struct ChangingCatalogRepository: CatalogRepository {
    private let state = ChangingCatalogState()

    func unlock() async { await state.unlock() }

    private func album() async -> Album {
        let base = lockedAlbum()
        return Album(
            id: base.id, title: base.title, artistID: base.artistID, artistName: base.artistName,
            year: base.year, trackCount: base.trackCount, price: base.price,
            storeProductID: base.storeProductID, isLocked: await state.isLocked, artworkHue: base.artworkHue
        )
    }

    func featuredArtists(cursor: String?) async throws -> Page<Artist> { Page(items: []) }
    func artist(id: String) async throws -> Artist { throw ContentError.notFound }
    func newReleases(cursor: String?) async throws -> Page<Album> { Page(items: [await album()]) }
    func albums(artistID: String, cursor: String?) async throws -> Page<Album> { Page(items: [await album()]) }
    func album(id: String) async throws -> Album { await album() }
    func tracks(albumID: String) async throws -> [Track] { [] }
}
