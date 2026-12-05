import Foundation
import Testing
@testable import Store

/// Revisa el contenido de `Vibra.storekit`; no comprueba que StoreKit lo cargue.
/// Lee el archivo del repositorio, así que solo funciona en el simulador del Mac que compila.
struct StoreKitFileTests {
    private struct Configuration: Decodable {
        struct Item: Decodable {
            let productID: String
            let type: String
            let displayPrice: String
            let recurringSubscriptionPeriod: String?
            let groupNumber: Int?
        }

        struct Group: Decodable {
            let subscriptions: [Item]
        }

        let products: [Item]
        let subscriptionGroups: [Group]
    }

    private func configuration() throws -> Configuration {
        var url = URL(filePath: #filePath)
        // StoreKitFileTests.swift → StoreTests → Tests → Store → Packages → raíz
        for _ in 1...5 { url.deleteLastPathComponent() }
        url.append(path: "Vibra.storekit")
        return try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: url))
    }

    @Test func definesExactlyTheExpectedProducts() throws {
        let file = try configuration()
        let ids = (file.products + file.subscriptionGroups.flatMap(\.subscriptions)).map(\.productID)

        #expect(ids.count == 12)
        #expect(ids.sorted() == StoreProductCheck.expectedProductIDs.sorted())
    }

    @Test func plansShareOneGroupAndServiceLevel() throws {
        let file = try configuration()
        let group = try #require(file.subscriptionGroups.first)
        #expect(file.subscriptionGroups.count == 1)

        let plans = group.subscriptions.sorted { $0.productID < $1.productID }
        #expect(plans.map(\.productID) == ["vibra.plan.annual", "vibra.plan.monthly"])
        #expect(plans.map(\.displayPrice) == ["149.90", "16.90"])
        #expect(plans.map(\.recurringSubscriptionPeriod) == ["P1Y", "P1M"])
        #expect(plans.allSatisfy { $0.type == "RecurringSubscription" && $0.groupNumber == 1 })
    }

    @Test func albumsAndTracksAreNonConsumables() throws {
        let products = try configuration().products

        #expect(products.allSatisfy { $0.type == "NonConsumable" })
        for product in products {
            let price = product.productID.hasPrefix("vibra.album.") ? "24.90" : "3.40"
            #expect(product.displayPrice == price, "\(product.productID)")
        }
    }
}
