/// Intenciones de reproducción. La implementación real la dará el paquete Playback.
///
/// La implementación debe ser `@Observable` para que las vistas reaccionen a `nowPlaying` e `issue`.
@MainActor
public protocol PlaybackControlling: AnyObject {
    var nowPlaying: NowPlaying? { get }
    /// Último bloqueo o fallo sin atender.
    var issue: PlaybackIssue? { get }
    /// La pista tiene audio listo y admite saltos de posición. Es `false` mientras carga.
    var canSeek: Bool { get }
    /// Hay más de una pista en la cola, así que tiene sentido ofrecer «anterior» y «siguiente».
    var hasQueue: Bool { get }

    /// Reproduce una canción suelta. Reemplaza la cola que hubiera.
    func play(_ track: Track, isPreview: Bool)
    /// Reproduce `tracks` una tras otra, empezando por la primera. Reemplaza la cola que hubiera.
    /// Las que no se pueden reproducir se saltan sin publicar un bloqueo. Sin pistas no hace nada.
    func play(queue tracks: [Track])
    func togglePlayPause()
    func skipToNext()
    func skipToPrevious()
    /// Lleva la pista abierta a `seconds`, acotado a su duración. No cambia si suena o está en pausa.
    func seek(to seconds: Double)
    func stop()
    /// Da por atendido `issue`.
    func clearIssue()
    /// Espera a que se resuelva la última pista pedida. Al volver, `nowPlaying` e `issue` dicen qué pasó.
    func waitUntilLoaded() async
}
