import Domain
import Foundation

/// El servidor ya no acepta el token de renovación.
struct RefreshRejectedError: Error {}

/// Dueño de la sesión y único lugar donde se renuevan los tokens (VIBR2-1069).
///
/// El backend revoca toda la familia si un token de renovación se usa dos veces, así que
/// varias respuestas 401 simultáneas tienen que compartir una sola renovación.
actor TokenRefresher {
    private let store: any TokenStore
    private let refresh: @Sendable (_ refreshToken: String) async throws -> SessionTokens

    private var cached: SessionTokens?
    private var inFlight: Task<String, any Error>?
    /// Cambia al iniciar o cerrar sesión, para descartar renovaciones de una sesión anterior.
    private var generation = 0
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]

    init(
        store: any TokenStore,
        refresh: @escaping @Sendable (_ refreshToken: String) async throws -> SessionTokens
    ) {
        self.store = store
        self.refresh = refresh
    }

    func accessToken() throws -> String? {
        try currentTokens()?.accessToken
    }

    /// `true` si hay una sesión que todavía se puede renovar.
    func hasSession(now: Date = .now) -> Bool {
        guard let tokens = try? currentTokens() else { return false }
        guard tokens.refreshTokenExpiresAt > now else {
            try? endSession()
            return false
        }
        return true
    }

    func startSession(_ tokens: SessionTokens) throws {
        discardPendingRefresh()
        try store.save(tokens)
        cached = tokens
    }

    func endSession() throws {
        discardPendingRefresh()
        cached = nil
        try store.clear()
    }

    /// Cierra la sesión porque el servidor la rechazó y avisa a la app.
    func expireSession() {
        try? endSession()
        for observer in observers.values {
            observer.yield()
        }
    }

    /// Avisa cada vez que la sesión caduca sin que lo pida el usuario.
    func expirations() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        let id = UUID()
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        return stream
    }

    /// Devuelve un token de acceso distinto del rechazado, renovando la sesión si hace falta.
    func accessToken(replacing rejected: String) async throws -> String {
        guard let current = try currentTokens() else { throw AuthError.sessionExpired }
        // Un 401 que llega tarde: otra solicitud ya renovó.
        guard current.accessToken == rejected else { return current.accessToken }
        if let inFlight { return try await inFlight.value }

        let task = Task { [generation] in
            try await performRefresh(using: current.refreshToken, generation: generation)
        }
        inFlight = task
        return try await task.value
    }

    private func performRefresh(using refreshToken: String, generation: Int) async throws -> String {
        defer {
            if generation == self.generation { inFlight = nil }
        }

        let tokens: SessionTokens
        do {
            tokens = try await refresh(refreshToken)
        } catch is RefreshRejectedError {
            if generation == self.generation { expireSession() }
            throw AuthError.sessionExpired
        }
        // Cualquier otro error (sin red, fallo del servidor) conserva la sesión.

        guard generation == self.generation else { throw AuthError.sessionExpired }

        // El token anterior ya no sirve: el nuevo se conserva en memoria aunque falle el llavero.
        cached = tokens
        try? store.save(tokens)
        return tokens.accessToken
    }

    private func currentTokens() throws -> SessionTokens? {
        if let cached { return cached }
        cached = try store.load()
        return cached
    }

    private func discardPendingRefresh() {
        generation += 1
        inFlight?.cancel()
        inFlight = nil
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }
}
