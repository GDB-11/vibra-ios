import DesignSystem
import Domain
import SwiftUI

/// Fila de una lista: portada provisional, nombre y número de canciones.
struct PlaylistRow: View {
    let playlist: Playlist
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CoverArtPlaceholder(hue: playlist.artworkHue, cornerRadius: 11)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                    Text(String(localized: "\(playlist.trackCount) canciones"))
                        .font(.caption)
                        .foregroundStyle(Theme.tertiaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(Theme.tertiaryText)
                    .accessibilityHidden(true)
            }
            .padding(10)
            .contentShape(Rectangle())
            .aeroCard(.subtle, cornerRadius: 15)
        }
        .buttonStyle(.plain)
    }
}
