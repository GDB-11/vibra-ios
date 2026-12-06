import Foundation
import StoreKit
import StoreKitTest
import Testing

@testable import Store

/// Pruebas contra la tienda local de StoreKit con `Vibra.storekit` (VIBR2-1129).
/// Desactivadas: `SKTestSession` falla en este paquete (`SKInternalErrorDomain Code=3`, `.notEntitled`)
/// porque el paquete de pruebas no tiene app anfitriona. Quita `.disabled` al moverlas a un destino
/// de pruebas con anfitrión.
@Suite(.serialized, .disabled("SKTestSession no funciona sin app anfitriona (VIBR2-1129)"))
struct StoreKitSessionTests {
    private let trackIDs = ["vibra.track.the_new_abnormal.01", "vibra.track.the_new_abnormal.02"]

    private func makeSession() throws -> SKTestSession {
        var url = URL(filePath: #filePath)
        // StoreKitSessionTests.swift → StoreTests → Tests → Store → Packages → raíz
        for _ in 1...5 { url.deleteLastPathComponent() }
        url.append(path: "Vibra.storekit")
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        return session
    }

    @Test func aLocalPurchaseReachesTheGatewayVerified() async throws {
        let session = try makeSession()
        _ = try await session.buyProduct(identifier: trackIDs[0])

        let unfinished = await LiveStoreKitGateway().unfinishedTransactions()

        let found = unfinished.contains { result in
            if case .verified(let transaction) = result { transaction.productID == trackIDs[0] } else { false }
        }
        #expect(found)
        session.clearTransactions()
    }

    /// No exige un resultado: imprime los identificadores antes y después de borrar las transacciones.
    @Test func recordsTransactionIDsAroundAClear() async throws {
        let session = try makeSession()
        var rounds: [[UInt64]] = []
        for _ in 1...2 {
            var ids: [UInt64] = []
            for productID in trackIDs {
                ids.append(try await session.buyProduct(identifier: productID).id)
            }
            rounds.append(ids)
            session.clearTransactions()
        }

        let repeated = Set(rounds[0]).intersection(rounds[1]).sorted()
        print("VIBR2-1129 antes: \(rounds[0]) · después: \(rounds[1]) · repetidos: \(repeated)")
        #expect(rounds.allSatisfy { Set($0).count == trackIDs.count })
    }
}
