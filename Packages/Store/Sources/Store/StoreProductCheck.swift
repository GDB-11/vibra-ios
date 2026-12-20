#if DEBUG
import OSLog
import StoreKit

/// Diagnóstico temporal: comprueba al arrancar que StoreKit carga los productos de `Vibra.storekit`.
///
/// La lista fija sirve solo para esta comprobación y su prueba. El servicio de StoreKit (VIBR2-1124)
/// debe tomar los `storeProductId` de la API.
public enum StoreProductCheck {
    static let expectedProductIDs: [String] = {
        var ids = ["vibra.plan.monthly", "vibra.plan.annual", "vibra.album.the_new_abnormal"]
        ids += (1...9).map { "vibra.track.the_new_abnormal.0\($0)" }

        let albums = [
            (slug: "a_whiter_shade_of_pale", trackCount: 1),
            (slug: "magical_mystery_tour", trackCount: 11),
            (slug: "is_this_it", trackCount: 11),
            (slug: "dancing_undercover", trackCount: 10),
            (slug: "room_on_fire", trackCount: 11),
            (slug: "tranquility_base_hotel_casino", trackCount: 11)
        ]
        for album in albums {
            ids.append("vibra.album.\(album.slug)")
            ids += (1...album.trackCount).map { number in
                "vibra.track.\(album.slug).1_\(number < 10 ? "0" : "")\(number)"
            }
        }
        return ids
    }()

    private static let logger = Logger(subsystem: "vibra.Vibra", category: "StoreKit")

    /// Pide los productos y registra cuántos llegan y cuáles faltan.
    public static func run() async {
        do {
            let products = try await Product.products(for: expectedProductIDs)
            logger.notice("Productos cargados: \(products.count)/\(expectedProductIDs.count)")
            for product in products.sorted(by: { $0.id < $1.id }) {
                logger.notice("\(product.id, privacy: .public): \(product.displayPrice, privacy: .public)")
            }
            let missing = Set(expectedProductIDs).subtracting(products.map(\.id)).sorted()
            if !missing.isEmpty {
                let list = missing.joined(separator: ", ")
                logger.error("Faltan productos: \(list, privacy: .public)")
            }
        } catch {
            let details = error as NSError
            logger.error("No se pudieron cargar los productos: \(details.domain, privacy: .public) \(details.code)")
        }
    }
}
#endif
