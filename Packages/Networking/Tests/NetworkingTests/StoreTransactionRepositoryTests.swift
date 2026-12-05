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

private struct SentRequest: Sendable {
    let method: String
    let path: String
    let idempotencyKey: String?
    let body: Data
}

private final class RecordingTransport: ClientTransport {
    private let status: Int
    private let body: String
    private let isOffline: Bool
    private let sent = Mutex<[SentRequest]>([])

    init(status: Int = 200, body: String = "{}", isOffline: Bool = false) {
        self.status = status
        self.body = body
        self.isOffline = isOffline
    }

    var requests: [SentRequest] { sent.withLock { $0 } }

    func send(
        _ request: HTTPRequest,
        body requestBody: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var data = Data()
        if let requestBody { data = try await Data(collecting: requestBody, upTo: 10_000) }
        let name = try #require(HTTPField.Name("Idempotency-Key"))
        let record = SentRequest(
            method: request.method.rawValue,
            path: request.path ?? "",
            idempotencyKey: request.headerFields[name],
            body: data
        )
        sent.withLock { $0.append(record) }
        if isOffline { throw URLError(.notConnectedToInternet) }

        let contentType = status < 300 ? "application/json" : "application/problem+json"
        let response = HTTPResponse(status: .init(code: status), headerFields: [.contentType: contentType])
        return (response, HTTPBody(body))
    }
}

private func makeRepository(_ transport: RecordingTransport) throws -> RemoteStoreTransactionRepository {
    RemoteStoreTransactionRepository(connection: APIConnection(
        baseURL: try #require(URL(string: "https://api.example.invalid")),
        transport: transport,
        store: SignedInStore()
    ))
}

private let subscribed = """
{
  "hasActiveSubscription": true,
  "subscription": {
    "planId": "33333333-3333-4333-8333-333333333333",
    "interval": "Monthly",
    "status": "Active",
    "currentPeriodEnd": "2026-12-05T10:00:00+00:00",
    "cancelAtPeriodEnd": false
  },
  "purchasedTrackIds": ["11111111-1111-4111-8111-111111111111"],
  "purchasedAlbumIds": []
}
"""

private let neverSubscribed = """
{ "hasActiveSubscription": false, "subscription": null, "purchasedTrackIds": [], "purchasedAlbumIds": [] }
"""

private func problem(_ name: String) -> String {
    #"{ "type": "urn:vibra:problem:\#(name)" }"#
}

private let key = UUID()
private let purchase = StoreTransactionRegistration(
    productID: "vibra.track.the_new_abnormal.01",
    transactionID: "7",
    expiresDate: nil
)

struct StoreTransactionRepositoryTests {
    @Test func sendsTheKeyAndTheExpirationInUTC() async throws {
        let transport = RecordingTransport(body: subscribed)
        let renewal = StoreTransactionRegistration(
            productID: "vibra.plan.monthly",
            transactionID: "8",
            expiresDate: Date(timeIntervalSince1970: 1_800_000_000)
        )

        let entitlements = try await makeRepository(transport).register(renewal, idempotencyKey: key)

        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.path == "/v1/storekit/transactions")
        #expect(request.idempotencyKey == key.uuidString.lowercased())
        let json = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(json["productId"] as? String == "vibra.plan.monthly")
        #expect(json["transactionId"] as? String == "8")
        #expect(json["expiresDate"] as? String == "2027-01-15T08:00:00Z")
        #expect(entitlements.hasActiveSubscription)
        #expect(entitlements.subscription?.status == .active)
        #expect(entitlements.subscription?.interval == .monthly)
        #expect(entitlements.subscription?.cancelsAtPeriodEnd == false)
        #expect(entitlements.purchasedTrackIDs == ["11111111-1111-4111-8111-111111111111"])
    }

    @Test func aPurchaseHasNoExpirationDate() async throws {
        let transport = RecordingTransport(body: neverSubscribed)

        let entitlements = try await makeRepository(transport).register(purchase, idempotencyKey: key)

        let request = try #require(transport.requests.first)
        let json = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(json["expiresDate"] == nil || json["expiresDate"] is NSNull)
        #expect(entitlements.subscription == nil)
    }

    @Test(arguments: [
        (400, "validation", StoreTransactionError.invalidRequest),
        (403, "demo-mode-disabled", .demoModeDisabled),
        (403, "other", .unexpected),
        (404, "product-not-found", .productNotFound),
        (404, "other", .unexpected),
        (409, "duplicate-purchase", .duplicatePurchase),
        (422, "idempotency-key-reused", .idempotencyKeyReused),
        (500, "unexpected", .serverUnavailable),
        (503, "unexpected", .serverUnavailable)
    ])
    func mapsRegistrationFailures(status: Int, type: String, expected: StoreTransactionError) async throws {
        let repository = try makeRepository(RecordingTransport(status: status, body: problem(type)))

        await #expect(throws: expected) {
            try await repository.register(purchase, idempotencyKey: key)
        }
    }

    @Test func noNetworkIsOffline() async throws {
        let repository = try makeRepository(RecordingTransport(isOffline: true))

        await #expect(throws: StoreTransactionError.offline) {
            try await repository.register(purchase, idempotencyKey: key)
        }
    }

    @Test func cancelsTheCurrentSubscription() async throws {
        let transport = RecordingTransport(body: subscribed)

        _ = try await makeRepository(transport).cancelSubscription()

        let request = try #require(transport.requests.first)
        #expect(request.method == "DELETE")
        #expect(request.path == "/v1/subscriptions/current")
    }

    @Test func cancelingWithoutSubscriptionIsReported() async throws {
        let repository = try makeRepository(
            RecordingTransport(status: 404, body: problem("no-active-subscription"))
        )

        await #expect(throws: StoreTransactionError.noActiveSubscription) {
            try await repository.cancelSubscription()
        }
    }
}
