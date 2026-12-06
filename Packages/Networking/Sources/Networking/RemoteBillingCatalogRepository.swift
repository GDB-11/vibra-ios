import Domain
import Foundation
import OpenAPIRuntime

/// Planes y compras del usuario contra `vibra-backend` (VIBR2-1131).
///
/// Los errores no conservan la solicitud ni la respuesta, así que registrarlos no expone tokens.
public struct RemoteBillingCatalogRepository: BillingCatalogRepository {
    private static let pageSize: Int32 = 20

    private let client: Client
    private let session: TokenRefresher

    public init(connection: APIConnection) {
        client = connection.client
        session = connection.session
    }

    public func plans() async throws -> [Plan] {
        try await mappingBillingErrors {
            switch try await client.listPlans() {
            case .ok(let ok):
                return try ok.body.json.items.map { Plan($0) }
            case .unauthorized:
                throw await expiredSession()
            case .badRequest:
                throw BillingError.unexpected
            case .internalServerError, .undocumented:
                throw BillingError.serverUnavailable
            }
        }
    }

    public func purchases(cursor: String?) async throws -> Page<PurchaseRecord> {
        try await mappingBillingErrors {
            switch try await client.listPurchases(query: .init(limit: Self.pageSize, cursor: cursor)) {
            case .ok(let ok):
                let page = try ok.body.json
                return Page(items: page.items.map { PurchaseRecord($0) }, nextCursor: page.nextCursor)
            case .unauthorized:
                throw await expiredSession()
            case .badRequest:
                throw BillingError.unexpected
            case .internalServerError, .undocumented:
                throw BillingError.serverUnavailable
            }
        }
    }

    /// Sigue en 401 después de renovar: la cuenta ya no sirve.
    private func expiredSession() async -> BillingError {
        await session.expireSession()
        return .sessionExpired
    }
}

/// Ejecuta una petición de facturación y traduce sus fallos a `BillingError`.
func mappingBillingErrors<Value: Sendable>(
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
        case let billingError as BillingError:
            throw billingError
        case let authError as AuthError where authError == .sessionExpired:
            throw BillingError.sessionExpired
        case let authError as AuthError where authError == .tooManyRequests:
            throw BillingError.serverUnavailable
        case is CancellationError:
            throw CancellationError()
        case let urlError as URLError:
            if urlError.code == .cancelled { throw CancellationError() }
            throw BillingError.offline
        default:
            throw BillingError.unexpected
        }
    }
}

private extension Plan {
    init(_ plan: Components.Schemas.PlanResponse) {
        let interval: Interval = switch plan.interval {
        case .monthly: .monthly
        case .annual: .annual
        }
        self.init(
            id: plan.id,
            interval: interval,
            price: Money(cents: Int(plan.priceCents), currencyCode: plan.currency),
            storeProductID: plan.storeProductId
        )
    }
}

private extension PurchaseRecord {
    init(_ purchase: Components.Schemas.PurchaseResponse) {
        let type: ItemType = switch purchase.itemType {
        case .track: .track
        case .album: .album
        }
        self.init(
            id: purchase.purchaseId,
            itemType: type,
            itemID: purchase.itemId,
            price: Money(cents: Int(purchase.priceCents), currencyCode: purchase.currency),
            purchasedAt: purchase.purchasedAt
        )
    }
}
