import Domain
import WidgetKit
import WidgetShared

/// Comparte con el widget, mediante el App Group, lo que suena en la app y le pide que se recargue.
enum WidgetController {
    static func sync(with nowPlaying: NowPlaying?, artworkKey: String?) {
        NowPlayingStore().save(nowPlaying.map { NowPlayingAttributes.ContentState($0, artworkKey: artworkKey) })
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingWidgetKind.value)
    }
}
