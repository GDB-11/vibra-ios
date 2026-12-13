import DesignSystem
import Domain
import SwiftUI

/// Candado sobre una portada.
struct LockBadge: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.caption2)
            .foregroundStyle(.white)
            .padding(6)
            .background(Theme.shadow.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
            .padding(6)
            .accessibilityLabel(String(localized: "Bloqueado"))
    }
}

struct AlbumCard: View {
    let album: Album
    let onSelect: (Album) -> Void

    var body: some View {
        Button {
            onSelect(album)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverArtView(
                    url: album.covers.url(minWidth: 600),
                    hue: album.artworkHue,
                    caption: album.covers.isEmpty ? String(localized: "PORTADA\n\(album.title)") : nil
                )
                .frame(width: 140, height: 140)
                .overlay(alignment: .topTrailing) {
                    if album.isLocked { LockBadge() }
                }
                .shadow(color: Theme.shadow.opacity(0.4), radius: 9, y: 6)
                Text(album.title)
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(album.artistName)
                    .font(.caption2)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
            }
            .frame(width: 140, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Una canción comprada, con el mismo tamaño que un álbum.
struct TrackCard: View {
    let track: Track
    let onSelect: (Track) -> Void

    var body: some View {
        Button {
            onSelect(track)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverArtView(url: track.coverURL, hue: track.artworkHue)
                    .frame(width: 140, height: 140)
                    .overlay(alignment: .topTrailing) {
                        if track.isLocked { LockBadge() }
                    }
                    .shadow(color: Theme.shadow.opacity(0.4), radius: 9, y: 6)
                Text(track.title)
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(track.artistName)
                    .font(.caption2)
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
            }
            .frame(width: 140, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ArtistCard: View {
    let artist: Artist
    let onSelect: (Artist) -> Void

    var body: some View {
        Button {
            onSelect(artist)
        } label: {
            VStack(spacing: 6) {
                CoverArtView(
                    url: artist.images.url(minWidth: 300),
                    hue: artist.artworkHue,
                    cornerRadius: 50,
                    initials: artist.initials
                )
                .frame(width: 100, height: 100)
                .shadow(color: Theme.shadow.opacity(0.4), radius: 9, y: 6)
                Text(artist.name)
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(width: 100)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Fallo de un estante o de una página, con la opción de reintentar.
struct RetryMessage: View {
    let message: String
    let retry: @MainActor () async -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.error)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            Button(String(localized: "Reintentar")) {
                Task { await retry() }
            }
            .buttonStyle(AeroSecondaryButtonStyle())
        }
    }
}
