import Foundation

// Contratos que las funcionalidades consumen. Las implementaciones reales irán en Networking
// (sobre el cliente generado) y las de ejemplo están en `Samples`.

public protocol AuthRepository: Sendable {
    func signIn(email: String, password: String) async throws
    func register(email: String, password: String, displayName: String) async throws
    /// `true` si hay una sesión guardada que se puede seguir usando.
    func restoreSession() async -> Bool
    /// Avisa cuando la sesión caduca sin que lo pida el usuario.
    func sessionExpirations() async -> AsyncStream<Void>
    func signOut() async throws
    func currentUser() async throws -> UserProfile
}

/// Lista de todas las pistas. Los fallos llegan como `ContentError`.
public protocol TrackListRepository: Sendable {
    func tracks(cursor: String?) async throws -> Page<Track>
    func track(id: String) async throws -> Track
}

/// Artistas, álbumes y las pistas de un álbum. Los fallos llegan como `ContentError`.
public protocol CatalogRepository: Sendable {
    /// Artistas destacados: primero los de lanzamientos más recientes.
    func featuredArtists(cursor: String?) async throws -> Page<Artist>
    func artist(id: String) async throws -> Artist
    /// Álbumes del más reciente al más antiguo.
    func newReleases(cursor: String?) async throws -> Page<Album>
    func albums(artistID: String, cursor: String?) async throws -> Page<Album>
    func album(id: String) async throws -> Album
    func tracks(albumID: String) async throws -> [Track]
}

/// Búsqueda en el catálogo. Los fallos llegan como `ContentError`.
public protocol SearchRepository: Sendable {
    /// Como máximo unos pocos resultados por tipo, del más parecido al menos.
    /// El backend exige entre 2 y 100 caracteres.
    func search(query: String) async throws -> SearchResults
}

/// Registro de lo que se escucha, para el historial.
public protocol PlayHistoryRecording: Sendable {
    func recordPlay(trackID: String, playedMs: Int) async throws
}

/// Listas, me gusta e historial del usuario. Los fallos llegan como `ContentError`,
/// salvo `PlaylistFullError`.
public protocol LibraryRepository: PlayHistoryRecording {
    func playlists(cursor: String?) async throws -> Page<Playlist>
    func playlist(id: String) async throws -> Playlist
    /// El backend admite nombres de 1 a 100 caracteres.
    func createPlaylist(name: String) async throws -> Playlist
    func entries(playlistID: String, cursor: String?) async throws -> Page<PlaylistEntry>
    /// El backend admite nombres de 1 a 100 caracteres.
    func renamePlaylist(id: String, to name: String) async throws -> Playlist
    func deletePlaylist(id: String) async throws
    /// `position` es el índice (desde 0) que ocupará la entrada en la lista completa.
    func moveEntry(_ entryID: String, inPlaylist playlistID: String, to position: Int) async throws
    func addTrack(_ trackID: String, toPlaylist playlistID: String) async throws
    /// Quita una entrada, no la canción: la misma canción puede estar varias veces en una lista.
    func removeEntry(_ entryID: String, fromPlaylist playlistID: String) async throws
    /// De la marcada más recientemente a la más antigua.
    func likedTracks(cursor: String?) async throws -> Page<Track>
    func setTrackLiked(_ isLiked: Bool, trackID: String) async throws
    /// De la reproducción más reciente a la más antigua.
    func history(cursor: String?) async throws -> Page<PlayEvent>
}

/// La lista ya tiene el máximo de canciones (`409`).
public struct PlaylistFullError: Error, Equatable, Sendable {
    public init() {}
}

public protocol StreamingRepository: Sendable {
    func streamAccess(trackID: String) async throws -> StreamAccess
}

/// Registro en el backend de lo que se compra con StoreKit (decisión 010).
/// Los fallos llegan como `StoreTransactionError`.
public protocol StoreTransactionRepository: Sendable {
    /// Código público de la cuenta con sesión iniciada (UUID).
    func accountID() async throws -> String
    /// La clave identifica la transacción para esta cuenta: se repite en los reintentos
    /// y nunca se usa con otros datos.
    func register(_ transaction: StoreTransactionRegistration, idempotencyKey: UUID) async throws -> Entitlements
    func entitlements() async throws -> Entitlements
    /// Comunica que la suscripción no se renovará; el acceso dura hasta el fin del periodo.
    func cancelSubscription() async throws -> Entitlements
}

/// Datos de facturación que solo se leen del backend. Los fallos llegan como `BillingError`.
public protocol BillingCatalogRepository: Sendable {
    func plans() async throws -> [Plan]
    /// De la compra más reciente a la más antigua.
    func purchases(cursor: String?) async throws -> Page<PurchaseRecord>
}

/// Compras, suscripción y derechos. Los fallos llegan como `BillingError`.
public protocol BillingRepository: Sendable {
    func entitlements() async throws -> Entitlements
    func plans() async throws -> [Plan]
    func purchases(cursor: String?) async throws -> Page<PurchaseRecord>
    func subscribe(toPlan id: Plan.ID) async throws -> BillingOutcome
    func purchaseTrack(_ track: Track) async throws -> BillingOutcome
    func purchaseAlbum(_ album: Album) async throws -> BillingOutcome
    func restorePurchases() async throws -> Entitlements
    /// La suscripción no se renovará; el acceso dura hasta el fin del periodo.
    func cancelSubscription() async throws -> Entitlements
}
