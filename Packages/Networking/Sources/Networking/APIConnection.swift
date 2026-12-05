import Foundation
import OpenAPIRuntime
import OpenAPIURLSession

/// Conexión con `vibra-backend` que comparten todos los repositorios remotos.
///
/// Crea una sola por app: tiene el único `TokenRefresher`. Con dos, ambos podrían usar el mismo
/// token de renovación y el backend revocaría la sesión.
public struct APIConnection: Sendable {
    let client: Client
    let session: TokenRefresher

    public init(baseURL: URL) {
        self.init(baseURL: baseURL, transport: URLSessionTransport(), store: KeychainTokenStore())
    }

    init(baseURL: URL, transport: any ClientTransport, store: any TokenStore) {
        let configuration = Configuration(dateTranscoder: LenientDateTranscoder())
        // La renovación usa un cliente sin el middleware, para no renovar en bucle.
        let anonymous = Client(serverURL: baseURL, configuration: configuration, transport: transport)
        let session = TokenRefresher(store: store) { refreshToken in
            try await RemoteAuthRepository.refresh(refreshToken, using: anonymous)
        }
        self.session = session
        client = Client(
            serverURL: baseURL,
            configuration: configuration,
            transport: transport,
            middlewares: [AuthMiddleware(session: session)]
        )
    }
}
