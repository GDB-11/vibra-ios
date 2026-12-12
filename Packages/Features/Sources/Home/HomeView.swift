import DesignSystem
import Domain
import SwiftUI

public struct HomeView: View {
    private static let quickPickCount = 6

    @State private var viewModel: HomeViewModel
    private let onSelectTrack: (Track) -> Void
    private let onSelectAlbum: (Album) -> Void
    private let onSelectArtist: (Artist) -> Void

    public init(
        viewModel: HomeViewModel,
        onSelectTrack: @escaping (Track) -> Void,
        onSelectAlbum: @escaping (Album) -> Void,
        onSelectArtist: @escaping (Artist) -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectTrack = onSelectTrack
        self.onSelectAlbum = onSelectAlbum
        self.onSelectArtist = onSelectArtist
    }

    public var body: some View {
        AsyncContentView(
            value: viewModel.state.value,
            hasFailed: viewModel.state.hasFailed,
            errorMessage: viewModel.loadErrorMessage
        ) {
            await viewModel.load()
        } content: { tracks in
            ScrollView {
                LazyVStack(spacing: 18) {
                    Text(viewModel.greeting())
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)

                    // La recarga falló, pero se conserva lo que ya se veía.
                    if let message = viewModel.loadErrorMessage {
                        errorText(message)
                    }

                    if tracks.isEmpty {
                        EmptyStateView(String(localized: "Todavía no hay canciones."))
                    } else {
                        quickPicks(Array(tracks.prefix(Self.quickPickCount)))
                        shelves
                        SectionTitle(String(localized: "Todas las canciones"))
                        trackList(tracks)
                        nextPageFooter
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .refreshable { await viewModel.load() }
        }
        .background { AeroBackground() }
        .task { await viewModel.loadIfNeeded() }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados nuevos.
            guard old != nil, new != nil else { return }
            Task { await viewModel.load() }
        }
    }

    /// Estantes horizontales de álbumes y artistas. Si fallan, la lista de pistas sigue visible.
    @ViewBuilder
    private var shelves: some View {
        if let message = viewModel.shelvesErrorMessage {
            VStack(spacing: 10) {
                errorText(message)
                Button(String(localized: "Reintentar")) {
                    Task { await viewModel.load() }
                }
                .buttonStyle(AeroSecondaryButtonStyle())
            }
        }
        if !viewModel.albums.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(String(localized: "Álbumes"))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(viewModel.albums) { album in
                            albumCard(album)
                        }
                    }
                }
            }
        }
        if !viewModel.artists.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(String(localized: "Artistas"))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(viewModel.artists) { artist in
                            artistCard(artist)
                        }
                    }
                }
            }
        }
    }

    private func albumCard(_ album: Album) -> some View {
        Button {
            onSelectAlbum(album)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverArtView(
                    url: album.covers.url(minWidth: 600),
                    hue: album.artworkHue,
                    caption: album.covers.isEmpty ? String(localized: "PORTADA\n\(album.title)") : nil
                )
                    .frame(width: 140, height: 140)
                    .overlay(alignment: .topTrailing) {
                        if album.isLocked {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(Theme.shadow.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                                .padding(6)
                                .accessibilityLabel(String(localized: "Bloqueado"))
                        }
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

    private func artistCard(_ artist: Artist) -> some View {
        Button {
            onSelectArtist(artist)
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

    private func quickPicks(_ tracks: [Track]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
            ForEach(tracks) { track in
                Button {
                    onSelectTrack(track)
                } label: {
                    HStack(spacing: 8) {
                        CoverArtView(url: track.coverURL, hue: track.artworkHue, cornerRadius: 8)
                            .frame(width: 48, height: 48)
                        Text(track.title)
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(6)
                    .contentShape(Rectangle())
                    .aeroCard(.subtle, cornerRadius: 12)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func trackList(_ tracks: [Track]) -> some View {
        LazyVStack(spacing: 1) {
            ForEach(tracks) { track in
                TrackRow(
                    leading: .cover(url: track.coverURL, hue: track.artworkHue),
                    title: track.title,
                    subtitle: track.artistName,
                    duration: track.durationSeconds.formattedAsTrackTime,
                    isLocked: track.isLocked
                ) {
                    onSelectTrack(track)
                }
            }
        }
    }

    /// Al llegar al final se pide la página siguiente; si falla, se ofrece reintentar.
    @ViewBuilder
    private var nextPageFooter: some View {
        if let message = viewModel.nextPageErrorMessage {
            VStack(spacing: 10) {
                errorText(message)
                Button(String(localized: "Reintentar")) {
                    Task { await viewModel.loadNextPage() }
                }
                .buttonStyle(AeroSecondaryButtonStyle())
            }
        } else if let cursor = viewModel.nextCursor {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity)
                .task(id: cursor) { await viewModel.loadNextPage() }
        }
    }

    private func errorText(_ message: String) -> some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(Theme.error)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

#Preview {
    HomeView(
        viewModel: HomeViewModel(repository: SampleTrackListRepository(), catalog: SampleCatalogRepository()),
        onSelectTrack: { _ in },
        onSelectAlbum: { _ in },
        onSelectArtist: { _ in }
    )
    .preferredColorScheme(.dark)
}
