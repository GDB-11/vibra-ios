import Domain
import WidgetKit
import WidgetShared

/// Comparte con el widget, mediante el App Group, lo que suena en la app y le pide que se recargue.
enum WidgetController {
    static func sync(with nowPlaying: NowPlaying?) {
        NowPlayingStore().save(nowPlaying.map(NowPlayingAttributes.ContentState.init))
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingWidgetKind.value)
    }
}
