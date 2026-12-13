import Domain
import Foundation
import Synchronization
import Testing

@testable import HomeFeature

@MainActor
struct HomeViewModelTests {
    @Test func cargaLosEstantesYOcultaLasComprasSiNoHay() async {
        let viewModel = makeHome()

        await viewModel.loadIfNeeded()

        #expect(viewModel.shelf(.newReleases).items == SampleData.albums.prefix(10).map { ShelfItem.album($0) })
        #expect(viewModel.shelf(.featuredArtists).items == [.artist(SampleData.artist)])
        #expect(viewModel.shelf(.purchases).items.isEmpty)
        #expect(viewModel.shelf(.purchases).error == nil)
        #expect(!viewModel.isEmpty)
    }

    @Test(arguments: [10, 11])
    func cadaEstanteTieneUnLimite(count: Int) async {
        let viewModel = makeHome(catalog: StubCatalog(releases: [nil: Page(items: albums(count))]))

        await viewModel.load()

        #expect(viewModel.shelf(.newReleases).items.count == 10)
        #expect(viewModel.shelf(.newReleases).hasMore == (count > 10))
    }

    @Test func ofreceVerTodoSiHayPaginaSiguiente() async {
        let catalog = StubCatalog(releases: [nil: Page(items: albums(3), nextCursor: "dos")])
        let viewModel = makeHome(catalog: catalog)

        await viewModel.load()

        #expect(viewModel.shelf(.newReleases).hasMore)
    }

    @Test func siFallaUnEstanteSeConservanLosDemasYSePuedeReintentar() async {
        let catalog = StubCatalog(releases: [nil: Page(items: albums(2))])
        catalog.failReleases(.offline)
        let viewModel = makeHome(catalog: catalog)

        await viewModel.load()

        #expect(viewModel.shelf(.newReleases).error == .offline)
        #expect(viewModel.shelf(.newReleases).errorMessage != nil)
        #expect(viewModel.shelf(.featuredArtists).items.count == 1)

        catalog.failReleases(nil)
        await viewModel.load(.newReleases)

        #expect(viewModel.shelf(.newReleases).error == nil)
        #expect(viewModel.shelf(.newReleases).items.count == 2)
    }

    @Test func siFallaLaRecargaSeConservaLoQueSeVeia() async {
        let catalog = StubCatalog(releases: [nil: Page(items: albums(2))])
        let viewModel = makeHome(catalog: catalog)
        await viewModel.load()

        catalog.failReleases(.unexpected)
        await viewModel.load()

        #expect(viewModel.shelf(.newReleases).items.count == 2)
        #expect(viewModel.shelf(.newReleases).error == .unexpected)
    }

    @Test func lasComprasConservanElOrdenYOmitenLoQueYaNoExiste() async throws {
        let album = try #require(SampleData.albums.first)
        let track = try #require(SampleData.tracks.first)
        let billing = StubBilling(pages: [nil: Page(items: [
            purchase("p1", .track, track.id),
            purchase("p2", .album, "retirado"),
            purchase("p3", .album, album.id)
        ])])
        let viewModel = makeHome(catalog: StubCatalog(releases: [nil: Page(items: [])]), billing: billing)

        await viewModel.load()

        #expect(viewModel.shelf(.purchases).items == [.track(track), .album(album)])
    }

    @Test func unFalloDeLasComprasSeMuestraEnSuEstante() async {
        let viewModel = makeHome(billing: StubBilling(failure: .offline))

        await viewModel.load()

        #expect(viewModel.shelf(.purchases).error == .offline)
        #expect(viewModel.shelf(.newReleases).error == nil)
    }

    @Test func verTodoAnadeLaPaginaSiguienteSinRepetir() async {
        let all = albums(3)
        let catalog = StubCatalog(releases: [
            nil: Page(items: Array(all[0...1]), nextCursor: "dos"),
            "dos": Page(items: Array(all[1...2]))
        ])
        let viewModel = makeShelf(catalog: catalog)

        await viewModel.load()
        await viewModel.loadNextPage()

        #expect(viewModel.state.value == all.map { ShelfItem.album($0) })
        #expect(viewModel.nextCursor == nil)
    }

    @Test func verTodoConservaLaListaSiFallaLaPaginaSiguiente() async {
        let catalog = StubCatalog(releases: [nil: Page(items: albums(2), nextCursor: "dos")])
        let viewModel = makeShelf(catalog: catalog)
        await viewModel.load()

        await viewModel.loadNextPage()

        #expect(viewModel.state.value?.count == 2)
        #expect(viewModel.nextPageError == .notFound)
        #expect(viewModel.nextCursor == "dos")
    }

    private func makeHome(
        catalog: any CatalogRepository = SampleCatalogRepository(),
        billing: any BillingRepository = SampleBillingRepository()
    ) -> HomeViewModel {
        HomeViewModel(catalog: catalog, tracks: SampleTrackListRepository(), billing: billing)
    }

    private func makeShelf(catalog: any CatalogRepository) -> ShelfViewModel {
        ShelfViewModel(
            shelf: .newReleases,
            catalog: catalog,
            tracks: SampleTrackListRepository(),
            billing: SampleBillingRepository()
        )
    }

    private func albums(_ count: Int) -> [Album] {
        (0..<count).map { index in
            Album(
                id: "album-\(index)", title: "Álbum \(index)", artistID: "a", artistName: "Artista", year: 2020,
                trackCount: 1, price: Money(cents: 100, currencyCode: "PEN"), storeProductID: nil,
                isLocked: false, artworkHue: 0
            )
        }
    }

    private func purchase(_ id: String, _ type: PurchaseRecord.ItemType, _ itemID: String) -> PurchaseRecord {
        PurchaseRecord(
            id: id, itemType: type, itemID: itemID,
            price: Money(cents: 100, currencyCode: "PEN"), purchasedAt: Date(timeIntervalSince1970: 0)
        )
    }
}

/// Novedades paginadas y con fallo configurable; el resto sale de los datos de ejemplo.
private final class StubCatalog: CatalogRepository {
    private let releases: [String?: Page<Album>]
    private let failure = Mutex<ContentError?>(nil)
    private let sample = SampleCatalogRepository()

    init(releases: [String?: Page<Album>]) {
        self.releases = releases
    }

    func failReleases(_ error: ContentError?) {
        failure.withLock { $0 = error }
    }

    func newReleases(cursor: String?) async throws -> Page<Album> {
        if let error = failure.withLock({ $0 }) { throw error }
        guard let page = releases[cursor] else { throw ContentError.notFound }
        return page
    }

    func featuredArtists(cursor: String?) async throws -> Page<Artist> {
        try await sample.featuredArtists(cursor: cursor)
    }

    func artist(id: String) async throws -> Artist { try await sample.artist(id: id) }
    func albums(artistID: String, cursor: String?) async throws -> Page<Album> { Page(items: []) }
    func album(id: String) async throws -> Album {
        if id == "retirado" { throw ContentError.notFound }
        return try await sample.album(id: id)
    }
    func tracks(albumID: String) async throws -> [Track] { [] }
}

/// Solo responde a la lista de compras. El álbum «retirado» no existe en el catálogo.
private struct StubBilling: BillingRepository {
    var pages: [String?: Page<PurchaseRecord>] = [:]
    var failure: BillingError?

    func purchases(cursor: String?) async throws -> Page<PurchaseRecord> {
        if let failure { throw failure }
        return pages[cursor] ?? Page(items: [])
    }

    func entitlements() async throws -> Entitlements { SampleData.entitlements }
    func plans() async throws -> [Plan] { [] }
    func subscribe(toPlan id: Plan.ID) async throws -> BillingOutcome { .completed }
    func purchaseTrack(_ track: Track) async throws -> BillingOutcome { .completed }
    func purchaseAlbum(_ album: Album) async throws -> BillingOutcome { .completed }
    func restorePurchases() async throws -> Entitlements { SampleData.entitlements }
    func cancelSubscription() async throws -> Entitlements { SampleData.entitlements }
}
