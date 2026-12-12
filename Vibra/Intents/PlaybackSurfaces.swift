import Domain

/// Actualiza el widget y la Live Activity después de un atajo: sin interfaz en pantalla,
/// las tareas de `RootView` no se ejecutan.
enum PlaybackSurfaces {
    static func sync(with nowPlaying: NowPlaying?) async {
        let shown = nowPlaying.flatMap { $0.isFinished ? nil : $0 }
        var artworkKey: String?
        if let track = shown?.track {
            artworkKey = await ArtworkController.prepare(for: track)
        }
        WidgetController.sync(with: shown, artworkKey: artworkKey)
        // El sistema puede negarse a crear una Live Activity con la app en segundo plano.
        await LiveActivityController.sync(with: shown, artworkKey: artworkKey)
    }
}
