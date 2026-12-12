import Domain
import OSLog
import WidgetKit
import WidgetShared

/// Comparte con el widget, mediante el App Group, lo que suena en la app y le pide que se recargue.
enum WidgetController {
    static func sync(with nowPlaying: NowPlaying?, artworkKey: String?) {
        NowPlayingStore().save(nowPlaying.map { NowPlayingAttributes.ContentState($0, artworkKey: artworkKey) })
        // TEMPORAL: diagnóstico del widget vacío al repetir una canción. Quitar al resolverlo.
        Logger(subsystem: "vibra.Vibra", category: "widget")
            .notice("app guarda: \(nowPlaying == nil ? "empty" : "playing", privacy: .public)")
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingWidgetKind.value)
    }
}
