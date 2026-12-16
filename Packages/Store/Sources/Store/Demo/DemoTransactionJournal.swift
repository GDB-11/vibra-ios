#if DEBUG
import Foundation

/// Transacción simulada, tal como se guarda en disco.
struct DemoTransactionRecord: Codable, Equatable, Sendable {
    let id: String
    let productID: String
    let purchaseDate: Date
    /// `nil` en pistas y álbumes.
    let expirationDate: Date?
    let appAccountToken: UUID
    var isFinished: Bool
    let isRenewal: Bool
}

/// Transacciones simuladas, también entre arranques: hace el papel de la cola de StoreKit.
///
/// No decide ningún derecho. Solo recuerda qué se compró para poder enviarlo al backend.
actor DemoTransactionJournal {
    private let fileURL: URL
    private var records: [DemoTransactionRecord]?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "demo-store-transactions.json")
    }

    func all() throws -> [DemoTransactionRecord] {
        if let records { return records }
        var loaded: [DemoTransactionRecord] = []
        if FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
            loaded = try JSONDecoder().decode([DemoTransactionRecord].self, from: Data(contentsOf: fileURL))
        }
        records = loaded
        return loaded
    }

    /// Devuelve la transacción sin finalizar que ya hubiera para esa cuenta y producto, o guarda
    /// la nueva. Ocurre en un solo paso del actor, así que dos llamadas a la vez no duplican.
    func addUnlessPending(_ record: DemoTransactionRecord) throws -> DemoTransactionRecord {
        var current = try all()
        if let pending = current.first(where: {
            !$0.isFinished && $0.productID == record.productID && $0.appAccountToken == record.appAccountToken
        }) {
            return pending
        }
        current.append(record)
        try save(current)
        return record
    }

    func finish(id: String) {
        do {
            var current = try all()
            guard let index = current.firstIndex(where: { $0.id == id }) else { return }
            current[index].isFinished = true
            try save(current)
        } catch {
            // Seguirá pendiente y se reenviará con la misma clave de idempotencia.
            storeLogger.error("Demo: no se pudo finalizar la transacción")
        }
    }

    func discardPendingRenewals(accountToken: UUID) throws {
        var current = try all()
        current.removeAll { $0.isRenewal && !$0.isFinished && $0.appAccountToken == accountToken }
        try save(current)
    }

    private func save(_ new: [DemoTransactionRecord]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(new).write(to: fileURL, options: .atomic)
        records = new
    }
}
#endif
