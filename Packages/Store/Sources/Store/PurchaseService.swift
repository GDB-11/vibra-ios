import Domain
import Foundation

/// Compras y suscripciones con StoreKit 2 (VIBR2-1124).
///
/// Crea uno por app y llama a `start()` al arrancar. Solo se finaliza una transacción cuando el
/// backend la acepta; sin sesión no se envía nada y todo queda pendiente en StoreKit.
public actor PurchaseService {
    private static let firstRetryDelay = Duration.seconds(5)
    private static let maxRetryDelay = Duration.seconds(300)

    private let repository: any StoreTransactionRepository
    private let gateway: any StoreKitGateway
    private let registrar: TransactionRegistrar
    private let monitor: RenewalMonitor
    private let sleep: @Sendable (Duration) async throws -> Void

    private var isSignedIn = false
    /// Cambia al iniciar o cerrar sesión, para abandonar el trabajo de la sesión anterior.
    private var generation = 0
    private var listeners: [Task<Void, Never>] = []
    /// Transacciones recibidas o por reintentar que `Transaction.unfinished` puede no incluir.
    private var inbox: [String: StoreTransaction] = [:]
    private var pass: Task<Void, Never>?
    private var needsAnotherPass = false
    private var needsEntitlements = false
    private var retry: Task<Void, Never>?
    private var retryDelay = PurchaseService.firstRetryDelay
    private var observers: [UUID: AsyncStream<StoreEvent>.Continuation] = [:]

    public init(repository: any StoreTransactionRepository) {
        self.init(
            repository: repository,
            gateway: LiveStoreKitGateway(),
            ledger: IdempotencyLedger(fileURL: IdempotencyLedger.defaultFileURL)
        )
    }

    init(
        repository: any StoreTransactionRepository,
        gateway: any StoreKitGateway,
        ledger: IdempotencyLedger,
        now: @escaping @Sendable () -> Date = { .now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.repository = repository
        self.gateway = gateway
        registrar = TransactionRegistrar(repository: repository, ledger: ledger)
        monitor = RenewalMonitor(repository: repository, gateway: gateway, now: now)
        self.sleep = sleep
    }

    // MARK: - Arranque y sesión

    /// Empieza a escuchar `Transaction.updates` y los cambios de renovación.
    public func start() {
        guard listeners.isEmpty else { return }
        let updates = gateway.transactionUpdates()
        let changes = gateway.renewalChanges()
        listeners = [
            Task { [weak self] in
                for await update in updates { await self?.received(update) }
            },
            Task { [weak self] in
                for await _ in changes { await self?.sync() }
            }
        ]
    }

    /// Hay sesión: envía lo pendiente.
    public func sessionStarted() async {
        if !isSignedIn {
            isSignedIn = true
            generation += 1
        }
        await sync()
    }

    public func sessionEnded() async {
        guard isSignedIn else { return }
        isSignedIn = false
        generation += 1
        pass?.cancel()
        pass = nil
        needsAnotherPass = false
        needsEntitlements = false
        cancelRetry()
        await registrar.cancelAll()
    }

    /// Reintenta lo pendiente y revisa la renovación al volver a primer plano.
    public func appBecameActive() async {
        await sync()
    }

    public func events() -> AsyncStream<StoreEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: StoreEvent.self)
        let id = UUID()
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        return stream
    }

    // MARK: - Comprar y restaurar

    /// Productos de la tienda para los `storeProductId` que entrega la API.
    public func products(ids: [String]) async throws -> [StoreProduct] {
        try await gateway.products(ids: ids)
    }

    /// Compra con `Product.purchase()` y registra el resultado (VIBR2-1125).
    public func purchase(productID: String) async throws -> PurchaseOutcome {
        guard isSignedIn else { throw PurchaseError.sessionRequired }
        let session = generation
        let accountID = try await repository.accountID()
        guard session == generation, let token = UUID(uuidString: accountID) else {
            throw PurchaseError.sessionRequired
        }

        switch try await gateway.purchase(productID: productID, accountToken: token) {
        case .cancelled:
            return .cancelled
        case .pending:
            return .pendingApproval
        case .success(.unverified(let productID)):
            logUnverified(productID)
            throw PurchaseError.unverified
        case .success(.verified(let transaction)):
            inbox[transaction.contentKey] = transaction
            // Si la sesión cambió durante la compra, la enviará la cuenta que la hizo.
            guard session == generation else { return .awaitingRegistration }
            let result = await registrar.process(transaction, accountID: accountID)
            guard session == generation else { return .awaitingRegistration }
            apply(result, to: transaction)
            switch result {
            case .registered(let entitlements):
                return .completed(entitlements)
            case .rejected(let reason, _):
                return .rejected(reason)
            case .retryLater:
                scheduleRetry()
                return .awaitingRegistration
            case .revoked, .skipped, .sessionExpired, .cancelled:
                return .awaitingRegistration
            }
        }
    }

    /// Reenvía lo pendiente y lo vigente en la tienda y devuelve los derechos (VIBR2-1128).
    public func restorePurchases() async throws -> Entitlements {
        guard isSignedIn else { throw PurchaseError.sessionRequired }
        let session = generation
        try await gateway.sync()
        let accountID = try await repository.accountID()
        await registrar.clearRejections()

        let transactions = await collect(includingEntitlements: true)
        for transaction in transactions {
            inbox[transaction.contentKey] = transaction
        }
        for transaction in transactions {
            guard session == generation else { throw PurchaseError.sessionRequired }
            let result = await registrar.process(transaction, accountID: accountID)
            guard session == generation else { throw PurchaseError.sessionRequired }
            apply(result, to: transaction)
            switch result {
            case .retryLater:
                scheduleRetry()
                throw PurchaseError.restoreIncomplete
            case .sessionExpired:
                throw StoreTransactionError.sessionExpired
            case .cancelled:
                throw CancellationError()
            case .registered, .revoked, .skipped, .rejected:
                continue
            }
        }

        let entitlements = try await repository.entitlements()
        needsEntitlements = false
        publish(.entitlementsChanged(entitlements))
        return entitlements
    }

    // MARK: - Envío de lo pendiente

    func received(_ update: StoreVerification) async {
        switch update {
        case .unverified(let productID):
            logUnverified(productID)
        case .verified(let transaction):
            inbox[transaction.contentKey] = transaction
            await sync()
        }
    }

    /// Una sola pasada a la vez; lo que llegue mientras tanto provoca otra.
    func sync() async {
        guard isSignedIn else { return }
        if let pass {
            needsAnotherPass = true
            await pass.value
            return
        }
        let session = generation
        let task = Task {
            repeat {
                needsAnotherPass = false
                await runPass(session: session)
            } while needsAnotherPass && session == generation
            if session == generation { pass = nil }
        }
        pass = task
        await task.value
    }

    private func runPass(session: Int) async {
        let accountID: String
        do {
            accountID = try await repository.accountID()
        } catch StoreTransactionError.sessionExpired {
            return
        } catch is CancellationError {
            return
        } catch {
            if session == generation { scheduleRetry() }
            return
        }

        await gateway.prepareTransactions(accountID: accountID)
        guard session == generation else { return }

        for transaction in await collect(includingEntitlements: false) {
            guard session == generation else { return }
            let result = await registrar.process(transaction, accountID: accountID)
            guard session == generation else { return }
            apply(result, to: transaction)
            switch result {
            case .retryLater:
                // Si el backend no está disponible, no tiene sentido enviar el resto.
                scheduleRetry()
                return
            case .sessionExpired, .cancelled:
                return
            case .registered, .revoked, .skipped, .rejected:
                continue
            }
        }
        guard session == generation else { return }

        if needsEntitlements {
            guard let entitlements = try? await repository.entitlements() else {
                if session == generation { scheduleRetry() }
                return
            }
            guard session == generation else { return }
            needsEntitlements = false
            publish(.entitlementsChanged(entitlements))
        }

        // Después de enviar lo pendiente, para que el backend ya conozca la suscripción.
        let check = await monitor.reportCancellation(accountID: accountID)
        guard session == generation else { return }
        switch check {
        case .reported(let entitlements):
            publish(.entitlementsChanged(entitlements))
            cancelRetry()
        case .nothingToReport:
            cancelRetry()
        case .retryLater:
            scheduleRetry()
        case .sessionExpired:
            return
        }
    }

    /// Deja de reintentar transacciones guardadas en memoria. Quien llama las quita antes del gateway.
    func discardPending(where shouldDiscard: @Sendable (StoreTransaction) -> Bool) {
        inbox = inbox.filter { !shouldDiscard($0.value) }
    }

    /// Transacciones por tratar, de la más antigua a la más reciente.
    private func collect(includingEntitlements: Bool) async -> [StoreTransaction] {
        var results = await gateway.unfinishedTransactions()
        if includingEntitlements {
            results += await gateway.currentEntitlements()
        }
        var byKey = inbox
        for result in results {
            switch result {
            case .verified(let transaction):
                byKey[transaction.contentKey] = transaction
            case .unverified(let productID):
                logUnverified(productID)
            }
        }
        return byKey.values.sorted { ($0.purchaseDate, $0.id) < ($1.purchaseDate, $1.id) }
    }

    private func apply(_ result: RegistrationResult, to transaction: StoreTransaction) {
        switch result {
        case .registered(let entitlements):
            inbox[transaction.contentKey] = nil
            if let entitlements {
                publish(.entitlementsChanged(entitlements))
            } else {
                needsEntitlements = true
                scheduleRetry()
            }
        case .revoked, .skipped:
            inbox[transaction.contentKey] = nil
        case .rejected(let reason, let isNew):
            // Se conserva para poder reintentarla al restaurar.
            if isNew { publish(.transactionRejected(productID: transaction.productID, reason: reason)) }
        case .retryLater, .sessionExpired, .cancelled:
            inbox[transaction.contentKey] = transaction
        }
    }

    // MARK: - Reintentos y avisos

    /// Espera 5 s y duplica la espera hasta 5 minutos mientras siga fallando.
    private func scheduleRetry() {
        guard isSignedIn, retry == nil else { return }
        let delay = retryDelay
        retryDelay = min(delay * 2, Self.maxRetryDelay)
        retry = Task { [weak self, sleep] in
            do { try await sleep(delay) } catch { return }
            await self?.retryNow()
        }
    }

    private func retryNow() async {
        guard !Task.isCancelled else { return }
        retry = nil
        await sync()
    }

    private func cancelRetry() {
        retry?.cancel()
        retry = nil
        retryDelay = Self.firstRetryDelay
    }

    private func publish(_ event: StoreEvent) {
        for observer in observers.values {
            observer.yield(event)
        }
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    private func logUnverified(_ productID: String) {
        storeLogger.error("Transacción sin verificar de \(productID, privacy: .public): no se envía")
    }
}
