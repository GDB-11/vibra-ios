/// Intenciones de reproducción. La implementación real la dará el paquete Playback.
///
/// La implementación debe ser `@Observable` para que las vistas reaccionen a `nowPlaying` e `issue`.
@MainActor
public protocol PlaybackControlling: AnyObject {
    var nowPlaying: NowPlaying? { get }
    /// Último bloqueo o fallo sin atender.
    var issue: PlaybackIssue? { get }

    func play(_ track: Track, isPreview: Bool)
    func togglePlayPause()
    func skipToNext()
    func skipToPrevious()
    func stop()
    /// Da por atendido `issue`.
    func clearIssue()
    /// Espera a que se resuelva la última pista pedida. Al volver, `nowPlaying` e `issue` dicen qué pasó.
    func waitUntilLoaded() async
}
