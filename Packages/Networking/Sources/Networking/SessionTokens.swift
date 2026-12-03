import Foundation

/// Tokens de una sesión. Solo se guardan en el llavero y nunca se registran.
struct SessionTokens: Codable, Equatable, Sendable {
    let accessToken: String
    let accessTokenExpiresAt: Date
    let refreshToken: String
    let refreshTokenExpiresAt: Date
}

/// Almacén persistente de la sesión.
protocol TokenStore: Sendable {
    func load() throws -> SessionTokens?
    func save(_ tokens: SessionTokens) throws
    func clear() throws
}
