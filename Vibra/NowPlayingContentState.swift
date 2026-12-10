import Domain
import WidgetShared

extension NowPlayingAttributes.ContentState {
    /// Lo que muestran el widget y la Live Activity a partir de lo que suena en la app.
    init(_ nowPlaying: NowPlaying) {
        self.init(
            title: nowPlaying.track.title,
            artistName: nowPlaying.track.artistName,
            albumTitle: nowPlaying.track.albumTitle,
            artworkHue: nowPlaying.track.artworkHue,
            progress: nowPlaying.progress,
            isPlaying: nowPlaying.isPlaying
        )
    }
}
