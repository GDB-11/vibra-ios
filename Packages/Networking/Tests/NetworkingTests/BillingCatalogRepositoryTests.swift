import Domain
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import Testing

@testable import Networking

private final class SignedInStore: TokenStore {
    private let tokens = Mutex<SessionTokens?>(
        SessionTokens(
            accessToken: "access",
            accessTokenExpiresAt: .now + 900,
            refreshToken: "refresh",
            refreshTokenExpiresAt: .now + 3600
        )
    )

    func load() throws -> SessionTokens? { tokens.withLock { $0 } }
    func save(_ newTokens: SessionTokens) throws { tokens.withLock { $0 = newTokens } }
    func clear() throws { tokens.withLock { $0 = nil } }
}

private final class StubTransport: ClientTransport {
    private let status: Int
    private let body: String
    private let isOffline: Bool
    private let sent = Mutex<[String]>([])

    init(status: Int = 200, body: String = "{}", isOffline: Bool = false) {
        self.status = status
        self.body = body
        self.isOffline = isOffline
    }

    var paths: [String] { sent.withLock { $0 } }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        sent.withLock { $0.append(request.path ?? "") }
        if isOffline { throw URLError(.notConnectedToInternet) }
        let contentType = status < 300 ? "application/json" : "application/problem+json"
        let response = HTTPResponse(status: .init(code: status), headerFields: [.contentType: contentType])
        return (response, HTTPBody(self.body))
    }
}

private func makeRepository(_ transport: StubTransport) throws -> RemoteBillingCatalogRepository {
    RemoteBillingCatalogRepository(connection: APIConnection(
        baseURL: try #require(URL(string: "https://api.example.invalid")),
        transport: transport,
        store: SignedInStore()
    ))
}

private let plansBody = """
{ "items": [
  { "id": "6f1c2a9e-3b47-4d0a-9c5e-1a2b3c4d5e6f", "interval": "Monthly", "priceCents": 999,
    "currency": "USD", "storeProductId": "vibra.plan.monthly" },
  { "id": "b8d4e7f1-5a26-4c93-8e0d-7f6a5b4c3d2e", "interval": "Annual", "priceCents": 8999,
    "currency": "USD", "storeProductId": "vibra.plan.annual" }
] }
"""

private let purchasesBody = """
{ "items": [
  { "purchaseId": "11111111-1111-4111-8111-111111111111", "itemType": "Album",
    "itemId": "22222222-2222-4222-8222-222222222222", "priceCents": 1299, "currency": "USD",
    "purchasedAt": "2026-12-05T10:00:00+00:00" },
  { "purchaseId": "33333333-3333-4333-8333-333333333333", "itemType": "Track",
    "itemId": "44444444-4444-4444-8444-444444444444", "priceCents": 199, "currency": "USD",
    "purchasedAt": "2026-12-04T10:00:00+00:00" }
], "nextCursor": "abc" }
"""

struct BillingCatalogRepositoryTests {
    @Test func readsPlansWithTheirStoreProduct() async throws {
        let plans = try await makeRepository(StubTransport(body: plansBody)).plans()

        #expect(plans.map(\.interval) == [.monthly, .annual])
        #expect(plans.first?.price == Money(cents: 999, currencyCode: "USD"))
        #expect(plans.last?.storeProductID == "vibra.plan.annual")
    }

    @Test func readsAPageOfPurchases() async throws {
        let transport = StubTransport(body: purchasesBody)

        let page = try await makeRepository(transport).purchases(cursor: nil)

        #expect(transport.paths.first?.hasPrefix("/v1/me/purchases") == true)
        #expect(page.items.map(\.itemType) == [.album, .track])
        #expect(page.items.first?.price.cents == 1299)
        #expect(page.nextCursor == "abc")
    }

    @Test func sendsTheCursor() async throws {
        let transport = StubTransport(body: #"{ "items": [], "nextCursor": null }"#)

        let page = try await makeRepository(transport).purchases(cursor: "abc")

        #expect(transport.paths.first?.contains("cursor=abc") == true)
        #expect(page.nextCursor == nil)
    }

    @Test(arguments: [(500, BillingError.serverUnavailable), (400, .unexpected)])
    func mapsFailures(status: Int, expected: BillingError) async throws {
        let repository = try makeRepository(StubTransport(status: status))

        await #expect(throws: expected) { try await repository.plans() }
    }

    @Test func noNetworkIsOffline() async throws {
        let repository = try makeRepository(StubTransport(isOffline: true))

        await #expect(throws: BillingError.offline) { try await repository.purchases(cursor: nil) }
    }
}
