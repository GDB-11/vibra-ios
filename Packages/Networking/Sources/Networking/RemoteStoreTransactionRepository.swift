import Domain
import Foundation
import OpenAPIRuntime

/// Transacciones de StoreKit y derechos contra `vibra-backend` (VIBR2-1127).
///
/// Los errores no conservan la solicitud ni la respuesta, así que registrarlos no expone tokens.
public struct RemoteStoreTransactionRepository: StoreTransactionRepository {
    private static let problemPrefix = "urn:vibra:problem:"

    private let client: Client
    private let session: TokenRefresher

    public init(connection: APIConnection) {
        client = connection.client
        session = connection.session
    }

    public func accountID() async throws -> String {
        try await mappingStoreErrors {
            switch try await client.getCurrentUser() {
            case .ok(let ok):
                return try ok.body.json.id
            case .unauthorized:
                throw await expiredSession()
            case .internalServerError, .undocumented:
                throw StoreTransactionError.serverUnavailable
            }
        }
    }

    public func register(
        _ transaction: StoreTransactionRegistration,
        idempotencyKey: UUID
    ) async throws -> Entitlements {
        try await mappingStoreErrors {
            let response = try await client.registerStoreKitTransaction(
                headers: .init(idempotencyKey: idempotencyKey.uuidString.lowercased()),
                body: .json(.init(
                    productId: transaction.productID,
                    transactionId: transaction.transactionID,
                    expiresDate: transaction.expiresDate
                ))
            )
            switch response {
            case .ok(let ok):
                return Entitlements(try ok.body.json)
            case .badRequest:
                throw StoreTransactionError.invalidRequest
            case .unauthorized:
                throw await expiredSession()
            case .forbidden(let forbidden):
                switch forbidden.body {
                case .applicationProblemJson(let problem):
                    throw Self.error(.demoModeDisabled, ifType: problem._type, is: "demo-mode-disabled")
                }
            case .notFound(let notFound):
                switch notFound.body {
                case .applicationProblemJson(let problem):
                    throw Self.error(.productNotFound, ifType: problem._type, is: "product-not-found")
                }
            case .conflict(let conflict):
                switch conflict.body {
                case .applicationProblemJson(let problem):
                    throw Self.error(.duplicatePurchase, ifType: problem._type, is: "duplicate-purchase")
                }
            case .unprocessableContent(let unprocessable):
                switch unprocessable.body {
                case .applicationProblemJson(let problem):
                    throw Self.error(.idempotencyKeyReused, ifType: problem._type, is: "idempotency-key-reused")
                }
            case .internalServerError, .undocumented:
                throw StoreTransactionError.serverUnavailable
            }
        }
    }

    public func entitlements() async throws -> Entitlements {
        try await mappingStoreErrors {
            switch try await client.getEntitlements() {
            case .ok(let ok):
                return Entitlements(try ok.body.json)
            case .unauthorized:
                throw await expiredSession()
            case .badRequest:
                throw StoreTransactionError.unexpected
            case .internalServerError, .undocumented:
                throw StoreTransactionError.serverUnavailable
            }
        }
    }

    public func cancelSubscription() async throws -> Entitlements {
        try await mappingStoreErrors {
            switch try await client.cancelSubscription() {
            case .ok(let ok):
                return Entitlements(try ok.body.json)
            case .unauthorized:
                throw await expiredSession()
            case .notFound(let notFound):
                switch notFound.body {
                case .applicationProblemJson(let problem):
                    throw Self.error(.noActiveSubscription, ifType: problem._type, is: "no-active-subscription")
                }
            case .badRequest:
                throw StoreTransactionError.unexpected
            case .internalServerError, .undocumented:
                throw StoreTransactionError.serverUnavailable
            }
        }
    }

    /// Sigue en 401 después de renovar: la cuenta ya no sirve.
    private func expiredSession() async -> StoreTransactionError {
        await session.expireSession()
        return .sessionExpired
    }

    /// Un estado con otro `type` no es la respuesta documentada: no se actúa sobre él.
    private static func error(
        _ expected: StoreTransactionError,
        ifType type: String?,
        is name: String
    ) -> StoreTransactionError {
        type == problemPrefix + name ? expected : .unexpected
    }

    private func mappingStoreErrors<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await operation()
        } catch {
            // Un fallo al renovar la sesión llega envuelto dos veces.
            var cause: any Error = error
            while let clientError = cause as? ClientError {
                cause = clientError.underlyingError
            }
            switch cause {
            case let storeError as StoreTransactionError:
                throw storeError
            case let authError as AuthError where authError == .sessionExpired:
                throw StoreTransactionError.sessionExpired
            case let authError as AuthError where authError == .tooManyRequests:
                throw StoreTransactionError.serverUnavailable
            case is CancellationError:
                throw CancellationError()
            case let urlError as URLError:
                if urlError.code == .cancelled { throw CancellationError() }
                throw StoreTransactionError.offline
            default:
                throw StoreTransactionError.unexpected
            }
        }
    }
}

private extension Entitlements {
    init(_ response: Components.Schemas.EntitlementsResponse) {
        self.init(
            hasActiveSubscription: response.hasActiveSubscription,
            subscription: response.subscription.map { SubscriptionState($0) },
            purchasedTrackIDs: Set(response.purchasedTrackIds),
            purchasedAlbumIDs: Set(response.purchasedAlbumIds)
        )
    }
}

private extension SubscriptionState {
    init(_ response: Components.Schemas.SubscriptionResponse) {
        let interval: Plan.Interval = switch response.interval {
        case .monthly: .monthly
        case .annual: .annual
        }
        let status: Status = switch response.status {
        case .active: .active
        case .canceled: .canceled
        case .pastDue: .pastDue
        case .expired: .expired
        }
        self.init(
            planID: response.planId,
            interval: interval,
            status: status,
            currentPeriodEnd: response.currentPeriodEnd,
            cancelsAtPeriodEnd: response.cancelAtPeriodEnd
        )
    }
}
