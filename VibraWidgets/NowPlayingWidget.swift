import DesignSystem
import OSLog
import SwiftUI
import WidgetKit
import WidgetShared

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    /// `nil` cuando no suena nada.
    let state: NowPlayingAttributes.ContentState?
}

/// Lee del App Group lo que comparte la app. La app pide cada recarga al cambiar de pista o de estado,
/// así que la línea de tiempo no se renueva sola y no gasta presupuesto de actualizaciones.
struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: .now, state: NowPlayingSample.state)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        // En la galería de widgets se enseña el ejemplo para que se vea cómo queda.
        let state = context.isPreview ? NowPlayingSample.state : NowPlayingStore().load()
        completion(NowPlayingEntry(date: .now, state: state))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let entry = NowPlayingEntry(date: .now, state: NowPlayingStore().load())
        // TEMPORAL: diagnóstico del widget vacío al repetir una canción. Quitar al resolverlo.
        Logger(subsystem: "vibra.Vibra", category: "widget")
            .notice("widget lee: \(entry.state == nil ? "empty" : "playing", privacy: .public)")
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NowPlayingWidgetKind.value, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "Reproduciendo ahora"))
        .description(String(localized: "La canción que suena en Vibra."))
        .supportedFamilies([.systemMedium])
    }
}

struct NowPlayingWidgetView: View {
    let entry: NowPlayingEntry

    var body: some View {
        Group {
            if let state = entry.state {
                playing(state)
            } else {
                empty
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                AeroBackground()
                GlassSheen()
            }
        }
        // Sin pista, el enlace solo abre la app.
        .widgetURL(VibraDeepLink.player)
    }

    // Sin barra de avance: el widget solo se recarga al cambiar de pista o de estado y se quedaría congelada.
    private func playing(_ state: NowPlayingAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Reproduciendo ahora"))
                .font(.caption2.bold())
                .foregroundStyle(Theme.tertiaryText)
            HStack(spacing: 12) {
                NowPlayingHeader(state: state, artworkSize: 60)
                PlayStateOrb(isPlaying: state.isPlaying, size: 38)
            }
            Label(
                state.isPlaying ? String(localized: "Reproduciendo") : String(localized: "En pausa"),
                systemImage: state.isPlaying ? "waveform" : "pause.circle"
            )
            .font(.caption.bold())
            .foregroundStyle(Theme.secondaryText)
        }
    }

    private var empty: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.navy)
                .frame(width: 60, height: 60)
                .background(Theme.gloss, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "No hay nada sonando"))
                    .font(.callout.bold())
                    .foregroundStyle(.white)
                Text(String(localized: "Abre Vibra para escuchar música"))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview(as: .systemMedium) {
    NowPlayingWidget()
} timeline: {
    NowPlayingEntry(date: .now, state: NowPlayingSample.state)
    NowPlayingEntry(date: .now, state: NowPlayingAttributes.ContentState(
        title: NowPlayingSample.state.title,
        artistName: NowPlayingSample.state.artistName,
        albumTitle: NowPlayingSample.state.albumTitle,
        artworkHue: NowPlayingSample.state.artworkHue,
        progress: NowPlayingSample.state.progress,
        isPlaying: false
    ))
    NowPlayingEntry(date: .now, state: nil)
}
