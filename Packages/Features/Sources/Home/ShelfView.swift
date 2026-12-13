import DesignSystem
import Domain
import SwiftUI

/// «Ver todo» de un estante de Inicio.
public struct ShelfView: View {
    @State private var viewModel: ShelfViewModel
    private let onSelectTrack: (Track) -> Void
    private let onSelectAlbum: (Album) -> Void
    private let onSelectArtist: (Artist) -> Void

    public init(
        viewModel: ShelfViewModel,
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
        } content: { items in
            ScrollView {
                LazyVStack(spacing: 18) {
                    // La recarga falló, pero se conserva lo que ya se veía.
                    if let message = viewModel.loadErrorMessage {
                        RetryMessage(message: message) { await viewModel.load() }
                    }

                    if items.isEmpty && viewModel.nextCursor == nil {
                        EmptyStateView(String(localized: "Todavía no hay nada aquí."))
                    } else {
                        content(items)
                        nextPageFooter
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .refreshable { await viewModel.load() }
        }
        .background { AeroBackground() }
        .navigationTitle(viewModel.shelf.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.loadIfNeeded() }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados nuevos.
            guard old != nil, new != nil else { return }
            Task { await viewModel.load() }
        }
    }

    /// Los álbumes y artistas van en cuadrícula; las canciones compradas, en filas debajo.
    @ViewBuilder
    private func content(_ items: [ShelfItem]) -> some View {
        let albums: [Album] = items.compactMap { item in
            if case .album(let album) = item { album } else { nil }
        }
        let artists: [Artist] = items.compactMap { item in
            if case .artist(let artist) = item { artist } else { nil }
        }
        let tracks: [Track] = items.compactMap { item in
            if case .track(let track) = item { track } else { nil }
        }

        if !albums.isEmpty {
            AlbumGrid(albums: albums, onSelect: onSelectAlbum)
        }
        if !artists.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14, alignment: .top)], spacing: 16) {
                ForEach(artists) { artist in
                    ArtistCard(artist: artist, onSelect: onSelectArtist)
                }
            }
        }
        if !tracks.isEmpty {
            LazyVStack(spacing: 1) {
                ForEach(tracks) { track in
                    TrackRow(
                        leading: .cover(url: track.coverURL, hue: track.artworkHue),
                        title: track.title,
                        subtitle: track.artistName,
                        duration: track.durationSeconds.formattedAsTrackTime,
                        isLocked: track.isLocked,
                        trackID: track.id
                    ) {
                        onSelectTrack(track)
                    }
                }
            }
        }
    }

    /// Al llegar al final se pide la página siguiente; si falla, se ofrece reintentar.
    @ViewBuilder
    private var nextPageFooter: some View {
        if let message = viewModel.nextPageErrorMessage {
            RetryMessage(message: message) { await viewModel.loadNextPage() }
        } else if let cursor = viewModel.nextCursor {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity)
                .task(id: cursor) { await viewModel.loadNextPage() }
        }
    }
}

#Preview {
    NavigationStack {
        ShelfView(
            viewModel: ShelfViewModel(
                shelf: .newReleases,
                catalog: SampleCatalogRepository(),
                tracks: SampleTrackListRepository(),
                billing: SampleBillingRepository()
            ),
            onSelectTrack: { _ in },
            onSelectAlbum: { _ in },
            onSelectArtist: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}
