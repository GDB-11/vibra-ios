/// Permiso del backend para descargar una pista. Los fallos llegan como `ContentError`.
public protocol DownloadAccessRepository: Sendable {
    func downloadAccess(trackID: String) async throws -> DownloadGrant
}

/// Lo que el reproductor necesita saber de las descargas.
public protocol LocalAudioProviding: Sendable {
    /// Si el periodo de la descarga terminó, consulta antes al backend.
    func localAudio(trackID: String) async -> LocalAudio
}

/// Descargas para escuchar sin conexión (VIBR2-1223).
///
/// La implementación debe ser `@Observable` para que las vistas reaccionen a los cambios.
@MainActor
public protocol DownloadsControlling: AnyObject, LocalAudioProviding {
    /// Pistas descargadas o descargándose, por título.
    var tracks: [DownloadedTrack] { get }
    var errorMessage: String? { get }

    func state(for trackID: String) -> DownloadState?
    func download(trackID: String)
    /// Cancela la descarga en curso o borra la terminada.
    func remove(trackID: String)
    func dismissError()
    /// Borra todo lo descargado. Se usa al cambiar de sesión.
    func removeAll() async
    /// Espera a que se procese lo que terminó mientras la app estaba en segundo plano.
    func handleBackgroundEvents() async
}
