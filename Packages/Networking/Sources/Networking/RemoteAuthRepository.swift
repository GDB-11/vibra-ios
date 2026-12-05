import Domain
import Foundation
import OpenAPIRuntime
import OpenAPIURLSession

/// Cuentas y sesiones contra `vibra-backend`, sobre el cliente generado.
public struct RemoteAuthRepository: AuthRepository {
    private let client: Client
    private let session: TokenRefresher

    public init(baseURL: URL) {
        self.init(baseURL: baseURL, transport: URLSessionTransport(), store: KeychainTokenStore())
    }

    init(baseURL: URL, transport: any ClientTransport, store: any TokenStore) {
        let configuration = Configuration(dateTranscoder: LenientDateTranscoder())
        // La renovación usa un cliente sin el middleware, para no renovar en bucle.
        let anonymous = Client(serverURL: baseURL, configuration: configuration, transport: transport)
        let session = TokenRefresher(store: store) { refreshToken in
            try await Self.refresh(refreshToken, using: anonymous)
        }
        self.session = session
        client = Client(
            serverURL: baseURL,
            configuration: configuration,
            transport: transport,
            middlewares: [AuthMiddleware(session: session)]
        )
    }

    public func signIn(email: String, password: String) async throws {
        try await mappingErrors {
            let response = try await client.login(body: .json(.init(email: email, password: password)))
            switch response {
            case .ok(let ok):
                try await session.startSession(SessionTokens(try ok.body.json))
            case .badRequest(let badRequest):
                switch badRequest.body {
                case .applicationProblemJson(let problem): throw Self.invalidInput(problem)
                }
            case .unauthorized:
                throw AuthError.invalidCredentials
            case .tooManyRequests:
                throw AuthError.tooManyRequests
            case .internalServerError, .undocumented:
                throw AuthError.unexpected
            }
        }
    }

    public func register(email: String, password: String, displayName: String) async throws {
        try await mappingErrors {
            let response = try await client.register(
                body: .json(.init(email: email, password: password, displayName: displayName))
            )
            switch response {
            case .created(let created):
                try await session.startSession(SessionTokens(try created.body.json))
            case .badRequest(let badRequest):
                switch badRequest.body {
                case .applicationProblemJson(let problem): throw Self.invalidInput(problem)
                }
            case .conflict:
                throw AuthError.emailTaken
            case .tooManyRequests:
                throw AuthError.tooManyRequests
            case .internalServerError, .undocumented:
                throw AuthError.unexpected
            }
        }
    }

    public func restoreSession() async -> Bool {
        await session.hasSession()
    }

    public func sessionExpirations() async -> AsyncStream<Void> {
        await session.expirations()
    }

    /// El backend no tiene cierre de sesión: basta con borrar los tokens locales.
    public func signOut() async throws {
        try await session.endSession()
    }

    public func currentUser() async throws -> UserProfile {
        try await mappingErrors {
            switch try await client.getCurrentUser() {
            case .ok(let ok):
                let user = try ok.body.json
                return UserProfile(displayName: user.displayName, email: user.email)
            case .unauthorized:
                // Sigue en 401 después de renovar: la cuenta ya no sirve.
                await session.expireSession()
                throw AuthError.sessionExpired
            case .internalServerError, .undocumented:
                throw AuthError.unexpected
            }
        }
    }

    private static func refresh(_ refreshToken: String, using client: Client) async throws -> SessionTokens {
        switch try await client.refreshSession(body: .json(.init(refreshToken: refreshToken))) {
        case .ok(let ok):
            return SessionTokens(try ok.body.json)
        case .badRequest, .unauthorized:
            throw RefreshRejectedError()
        case .tooManyRequests:
            // No rechaza el token: la sesión se conserva y se puede renovar más tarde.
            throw AuthError.tooManyRequests
        case .internalServerError, .undocumented:
            throw AuthError.unexpected
        }
    }

    private static func invalidInput(_ problem: Components.Schemas.ValidationProblemDetails) -> AuthError {
        let fields = problem.errors?.additionalProperties ?? [:]
        return .invalidInput(fields.sorted { $0.key < $1.key }.flatMap(\.value))
    }

    /// Traduce los errores del transporte a `AuthError`.
    private func mappingErrors<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await operation()
        } catch {
            let cause = (error as? ClientError)?.underlyingError ?? error
            switch cause {
            case let authError as AuthError:
                throw authError
            case is CancellationError:
                throw CancellationError()
            case let urlError as URLError:
                if urlError.code == .cancelled { throw CancellationError() }
                throw AuthError.offline
            default:
                throw AuthError.unexpected
            }
        }
    }
}

private extension SessionTokens {
    init(_ tokens: Components.Schemas.AuthTokens) {
        self.init(
            accessToken: tokens.accessToken,
            accessTokenExpiresAt: tokens.accessTokenExpiresAt,
            refreshToken: tokens.refreshToken,
            refreshTokenExpiresAt: tokens.refreshTokenExpiresAt
        )
    }
}
