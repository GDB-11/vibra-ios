import Domain

/// Pide una página de un estante. La usan Inicio y «Ver todo». Los fallos llegan como `ContentError`.
struct ShelfLoader: Sendable {
    let catalog: any CatalogRepository
    let tracks: any TrackListRepository
    let billing: any BillingRepository

    func page(_ shelf: HomeShelf, cursor: String?) async throws -> Page<ShelfItem> {
        switch shelf {
        case .newReleases:
            let page = try await catalog.newReleases(cursor: cursor)
            return Page(items: page.items.map { .album($0) }, nextCursor: page.nextCursor)
        case .featuredArtists:
            let page = try await catalog.featuredArtists(cursor: cursor)
            return Page(items: page.items.map { .artist($0) }, nextCursor: page.nextCursor)
        case .purchases:
            return try await purchases(cursor: cursor)
        }
    }

    private func purchases(cursor: String?) async throws -> Page<ShelfItem> {
        let purchased = PurchasedCatalog(billing: billing, catalog: catalog, tracks: tracks)
        let page = try await purchased.page(cursor: cursor)
        let items: [ShelfItem] = page.items.map {
            switch $0 {
            case .album(let album): .album(album)
            case .track(let track): .track(track)
            }
        }
        return Page(items: items, nextCursor: page.nextCursor)
    }
}
