/// Un álbum o una canción que el usuario compró.
public enum PurchasedItem: Identifiable, Hashable, Sendable {
    case album(Album)
    case track(Track)

    public var id: String {
        switch self {
        case .album(let album): "album-\(album.id)"
        case .track(let track): "track-\(track.id)"
        }
    }
}

/// Compras del usuario con sus datos del catálogo. La usan Inicio y Biblioteca.
/// Los fallos llegan como `ContentError`.
public struct PurchasedCatalog: Sendable {
    private let billing: any BillingRepository
    private let catalog: any CatalogRepository
    private let tracks: any TrackListRepository

    public init(
        billing: any BillingRepository,
        catalog: any CatalogRepository,
        tracks: any TrackListRepository
    ) {
        self.billing = billing
        self.catalog = catalog
        self.tracks = tracks
    }

    /// De la compra más reciente a la más antigua. Las compras solo traen el ID,
    /// así que se pide cada álbum o canción, a la vez y sin perder el orden.
    public func page(cursor: String?) async throws -> Page<PurchasedItem> {
        let page: Page<PurchaseRecord>
        do {
            page = try await billing.purchases(cursor: cursor)
        } catch let error as BillingError {
            throw Self.contentError(for: error)
        }

        let items = try await withThrowingTaskGroup(of: (Int, PurchasedItem?).self) { group in
            for (index, purchase) in page.items.enumerated() {
                group.addTask { (index, try await item(for: purchase)) }
            }
            var found: [Int: PurchasedItem] = [:]
            for try await (index, item) in group {
                found[index] = item
            }
            return page.items.indices.compactMap { found[$0] }
        }
        return Page(items: items, nextCursor: page.nextCursor)
    }

    /// `nil` si lo comprado ya no está en el catálogo: se omite en lugar de fallar toda la página.
    private func item(for purchase: PurchaseRecord) async throws -> PurchasedItem? {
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
