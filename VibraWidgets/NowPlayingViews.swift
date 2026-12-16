import AppIntents
import DesignSystem
import SwiftUI
import UIKit
import WidgetShared

// Los widgets no pueden desenfocar en vivo de forma fiable, así que el cristal se simula con degradados.
// Solo reproducir y pausar están conectados; anterior y siguiente esperan a la cola de reproducción.

/// Portada, título y artista.
struct NowPlayingHeader: View {
    let state: NowPlayingAttributes.ContentState
    let artworkSize: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            NowPlayingArtwork(state: state, cornerRadius: artworkSize * 0.2)
                .frame(width: artworkSize, height: artworkSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title)
                    .font(.callout.bold())
                    .foregroundStyle(.white)
                Text(state.subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Miniatura que la app dejó en el App Group; sin ella, la portada provisional.
struct NowPlayingArtwork: View {
    let state: NowPlayingAttributes.ContentState
    let cornerRadius: CGFloat

    var body: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .accessibilityHidden(true)
        } else {
            CoverArtPlaceholder(hue: state.artworkHue, cornerRadius: cornerRadius)
        }
    }

    private var image: UIImage? {
        guard let key = state.artworkKey, let url = ArtworkStore().fileURL(for: key) else { return nil }
        return UIImage(contentsOfFile: url.path())
    }
}

/// Esfera con el estado de reproducción.
struct PlayStateOrb: View {
    let isPlaying: Bool
    let size: CGFloat

    var body: some View {
        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(Theme.navy)
            .frame(width: size, height: size)
            .background(Theme.gloss, in: Circle())
            .overlay { Circle().stroke(Theme.rim, lineWidth: 1) }
            .accessibilityHidden(true)
    }
}

/// La esfera como botón. El intent se ejecuta en el proceso de la app, sin abrirla.
struct PlayPauseButton: View {
    let isPlaying: Bool
    let size: CGFloat

    var body: some View {
        Button(intent: SetPlaybackIntent(playing: !isPlaying)) {
            PlayStateOrb(isPlaying: isPlaying, size: size)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? String(localized: "Pausar") : String(localized: "Reproducir"))
    }
}

/// Velo claro con borde que imita el cristal Aero.
struct GlassSheen: View {
    var body: some View {
        LinearGradient(
            colors: [.white.opacity(0.26), .white.opacity(0.04)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
