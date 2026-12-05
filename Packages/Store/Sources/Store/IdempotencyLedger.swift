import Foundation

/// Guarda la `Idempotency-Key` de cada transacción y cuenta, también entre arranques (VIBR2-1127).
///
/// La clave se busca por la cuenta y todos los datos que distinguen la transacción: si alguno
/// cambia, la clave es otra, así que una clave nunca viaja con datos distintos. No es un secreto,
/// por eso no va en el llavero.
actor IdempotencyLedger {
    private struct Entry: Codable {
        let accountID: String
        let transaction: String
        let key: UUID
    }

    private let fileURL: URL
    private var entries: [Entry]?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "store-idempotency.json")
    }

    /// Devuelve la clave guardada o crea una. La nueva queda escrita en disco antes de devolverla:
    /// si no se puede guardar, lanza y la transacción no se envía.
    func key(accountID: String, transaction: String) throws -> UUID {
        var current = try load()
        if let entry = current.first(where: { $0.accountID == accountID && $0.transaction == transaction }) {
            return entry.key
        }
        let entry = Entry(accountID: accountID, transaction: transaction, key: UUID())
        current.append(entry)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(current).write(to: fileURL, options: .atomic)
        entries = current
        return entry.key
    }

    private func load() throws -> [Entry] {
        if let entries { return entries }
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return [] }
        // Un fallo de lectura se propaga para no pisar las claves guardadas.
        let data = try Data(contentsOf: fileURL)
        do {
            let loaded = try JSONDecoder().decode([Entry].self, from: data)
            entries = loaded
            return loaded
        } catch {
            // Ilegible: se empieza de nuevo. Las claves nuevas son aleatorias y el backend
            // responde 200 a lo que ya tiene registrado.
            storeLogger.error("El registro de claves de idempotencia no se puede leer; se descarta")
            return []
        }
    }
}
