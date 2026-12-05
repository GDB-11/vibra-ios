import Domain
import Foundation

enum RegistrationResult: Equatable, Sendable {
    /// Aceptada y finalizada. `nil` si no se pudieron releer los derechos.
    case registered(Entitlements?)
    /// Revocada: no hay reembolsos, así que no se envía y se finaliza.
    case revoked
    /// De otra cuenta de Vibra o de un tipo que no se vende: no se toca.
    case skipped
    /// No se finaliza. `isNew` es `false` si ya se había rechazado en este arranque.
    case rejected(StoreRejection, isNew: Bool)
    /// No se finaliza y se reintenta más tarde.
    case retryLater
    /// No se finaliza; se enviará al volver a iniciar sesión.
    case sessionExpired
    case cancelled
}

/// Decide qué pasa con una transacción según la respuesta del backend (VIBR2-1127).
actor TransactionRegistrar {
    private let repository: any StoreTransactionRepository
    private let ledger: IdempotencyLedger
    private var rejections: [String: StoreRejection] = [:]
    private var inFlight: [String: Task<RegistrationResult, Never>] = [:]

    init(repository: any StoreTransactionRepository, ledger: IdempotencyLedger) {
        self.repository = repository
        self.ledger = ledger
    }

    /// `purchase()` y `Transaction.updates` pueden entregar a la vez la misma transacción:
    /// comparten un solo envío.
    func process(_ transaction: StoreTransaction, accountID: String) async -> RegistrationResult {
        let id = "\(accountID)|\(transaction.contentKey)"
        if let running = inFlight[id] { return await running.value }

        let task = Task { await register(transaction, accountID: accountID, id: id) }
        inFlight[id] = task
        let result = await task.value
        if inFlight[id] == task { inFlight[id] = nil }
        return result
    }

    /// Permite volver a enviar lo rechazado (al restaurar compras).
    func clearRejections() {
        rejections = [:]
    }

    func cancelAll() {
        for task in inFlight.values { task.cancel() }
        inFlight = [:]
    }

    private func register(
        _ transaction: StoreTransaction,
        accountID: String,
        id: String
    ) async -> RegistrationResult {
        guard transaction.kind != .unsupported, transaction.belongs(to: accountID) else { return .skipped }

        if transaction.revocationDate != nil {
            log("revocada; no se envía", transaction)
            await transaction.finish()
            return .revoked
        }
        if let reason = rejections[id] { return .rejected(reason, isNew: false) }

        var expiresDate: Date?
        if transaction.kind == .autoRenewable {
            guard let expiration = transaction.expirationDate else {
                return reject(.missingExpirationDate, transaction, id: id)
            }
            expiresDate = expiration
        }

        let key: UUID
        do {
            key = try await ledger.key(accountID: accountID, transaction: transaction.contentKey)
        } catch {
            log("no se pudo guardar la clave; se reintentará", transaction)
            return .retryLater
        }
        guard !Task.isCancelled else { return .cancelled }

        do {
            let entitlements = try await repository.register(
                StoreTransactionRegistration(
                    productID: transaction.productID,
                    transactionID: transaction.id,
                    expiresDate: expiresDate
                ),
                idempotencyKey: key
            )
            await transaction.finish()
            log("200; finalizada", transaction)
            return .registered(entitlements)
        } catch is CancellationError {
            return .cancelled
        } catch {
            switch error as? StoreTransactionError ?? .unexpected {
            case .duplicatePurchase:
                await transaction.finish()
                log("409 duplicate-purchase; finalizada", transaction)
                return .registered(try? await repository.entitlements())
            case .invalidRequest:
                return reject(.invalidRequest, transaction, id: id)
            case .productNotFound:
                return reject(.productNotFound, transaction, id: id)
            case .idempotencyKeyReused:
                return reject(.idempotencyKeyReused, transaction, id: id)
            case .sessionExpired:
                return .sessionExpired
            case .demoModeDisabled:
                log("403 demo-mode-disabled; se reintentará", transaction)
                return .retryLater
            case .offline, .serverUnavailable, .noActiveSubscription, .unexpected:
                log("sin respuesta válida; se reintentará", transaction)
                return .retryLater
            }
        }
    }

    private func reject(
        _ reason: StoreRejection,
        _ transaction: StoreTransaction,
        id: String
    ) -> RegistrationResult {
        rejections[id] = reason
        let description = switch reason {
        case .invalidRequest: "400"
        case .productNotFound: "404 product-not-found"
        case .idempotencyKeyReused: "422 idempotency-key-reused"
        case .missingExpirationDate: "suscripción sin caducidad"
        }
        storeLogger.error("""
        Transacción rechazada (\(description, privacy: .public)), sin finalizar. Producto \
        \(transaction.productID, privacy: .public), transacción \(transaction.id, privacy: .private)
        """)
        return .rejected(reason, isNew: true)
    }

    private func log(_ message: String, _ transaction: StoreTransaction) {
        storeLogger.notice("""
        Transacción de \(transaction.productID, privacy: .public) \
        (\(transaction.id, privacy: .private)): \(message, privacy: .public)
        """)
    }
}
