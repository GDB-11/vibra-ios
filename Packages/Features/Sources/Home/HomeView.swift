import DesignSystem
import Domain
import SwiftUI

public struct HomeView: View {
    @State private var viewModel: HomeViewModel
    private let onSelectTrack: (Track) -> Void
    private let onSelectAlbum: (Album) -> Void
    private let onSelectArtist: (Artist) -> Void
    private let onShowAll: (HomeShelf) -> Void

    public init(
        viewModel: HomeViewModel,
        onSelectTrack: @escaping (Track) -> Void,
        onSelectAlbum: @escaping (Album) -> Void,
        onSelectArtist: @escaping (Artist) -> Void,
        onShowAll: @escaping (HomeShelf) -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectTrack = onSelectTrack
        self.onSelectAlbum = onSelectAlbum
        self.onSelectArtist = onSelectArtist
        self.onShowAll = onShowAll
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text(viewModel.greeting())
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                ForEach(HomeShelf.allCases, id: \.self) { shelf in
                    section(shelf)
                }

                if viewModel.isEmpty {
                    EmptyStateView(String(localized: "Todavía no hay música."))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .refreshable { await viewModel.load() }
        .background { AeroBackground() }
        .task { await viewModel.loadIfNeeded() }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados y las compras nuevas.
            guard old != nil, new != nil else { return }
            Task { await viewModel.load() }
        }
    }

    @ViewBuilder
    private func section(_ shelf: HomeShelf) -> some View {
        let state = viewModel.shelf(shelf)
        // «Tus compras» no aparece mientras no se sepa que hay alguna.
        let isLoadingFirstTime = state.isLoading && !state.hasLoaded && shelf != .purchases
        if !state.items.isEmpty || state.error != nil || isLoadingFirstTime {
            VStack(spacing: 10) {
                HStack {
                    SectionTitle(shelf.title)
                    if state.hasMore {
                        Button(String(localized: "Ver todo")) {
                            onShowAll(shelf)
                        }
                        .font(.footnote.bold())
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityHint(shelf.title)
                    }
                }

                if let message = state.errorMessage {
                    RetryMessage(message: message) { await viewModel.load(shelf) }
                }

                if isLoadingFirstTime {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity)
                } else if !state.items.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(state.items) { item in
                                card(item)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ item: ShelfItem) -> some View {
        switch item {
        case .album(let album): AlbumCard(album: album, onSelect: onSelectAlbum)
        case .artist(let artist): ArtistCard(artist: artist, onSelect: onSelectArtist)
        case .track(let track): TrackCard(track: track, onSelect: onSelectTrack)
        }
    }
}

#Preview {
    HomeView(
        viewModel: HomeViewModel(
            catalog: SampleCatalogRepository(),
            tracks: SampleTrackListRepository(),
            billing: SampleBillingRepository()
        ),
        onSelectTrack: { _ in },
        onSelectAlbum: { _ in },
        onSelectArtist: { _ in },
        onShowAll: { _ in }
    )
    .preferredColorScheme(.dark)
}
