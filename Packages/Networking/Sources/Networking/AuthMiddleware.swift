import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Añade el token de acceso y, ante un 401, renueva la sesión y repite la solicitud una vez.
struct AuthMiddleware: ClientMiddleware {
    /// Operaciones que no llevan sesión.
    private static let anonymousOperations: Set<String> = ["register", "login", "refreshSession"]
    private static let maxBodyBytes = 1_048_576

    let session: TokenRefresher

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        guard !Self.anonymousOperations.contains(operationID),
              let token = try await session.accessToken()
        else { return try await next(request, body, baseURL) }

        // El cuerpo se guarda en memoria para poder enviarlo dos veces.
        var bodyData: Data?
        if let body {
            bodyData = try await Data(collecting: body, upTo: Self.maxBodyBytes)
        }

        let first = try await next(authorized(request, with: token), bodyData.map { HTTPBody($0) }, baseURL)
        guard first.0.status.code == 401 else { return first }

        let newToken = try await session.accessToken(replacing: token)
        return try await next(authorized(request, with: newToken), bodyData.map { HTTPBody($0) }, baseURL)
    }

    private func authorized(_ request: HTTPRequest, with token: String) -> HTTPRequest {
        var request = request
        request.headerFields[.authorization] = "Bearer \(token)"
        return request
    }
}
