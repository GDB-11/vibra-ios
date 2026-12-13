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

    /// Las compras solo traen el ID, así que se pide cada álbum o canción, a la vez y sin perder el orden.
    private func purchases(cursor: String?) async throws -> Page<ShelfItem> {
        let page: Page<PurchaseRecord>
        do {
            page = try await billing.purchases(cursor: cursor)
        } catch let error as BillingError {
            throw Self.contentError(for: error)
        }

        let items = try await withThrowingTaskGroup(of: (Int, ShelfItem?).self) { group in
            for (index, purchase) in page.items.enumerated() {
                group.addTask { (index, try await item(for: purchase)) }
            }
            var found: [Int: ShelfItem] = [:]
            for try await (index, item) in group {
                found[index] = item
            }
            return page.items.indices.compactMap { found[$0] }
        }
        return Page(items: items, nextCursor: page.nextCursor)
    }

    /// `nil` si lo comprado ya no está en el catálogo: se omite en lugar de fallar el estante.
    private func item(for purchase: PurchaseRecord) async throws -> ShelfItem? {
        do {
            switch purchase.itemType {
            case .album: return .album(try await catalog.album(id: purchase.itemID))
            case .track: return .track(try await tracks.track(id: purchase.itemID))
            }
        } catch ContentError.notFound {
            return nil
        }
    }

    private static func contentError(for error: BillingError) -> ContentError {
        switch error {
        case .offline: .offline
        case .sessionExpired: .sessionExpired
        default: .unexpected
        }
    }
}
