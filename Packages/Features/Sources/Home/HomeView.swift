import DesignSystem
import Domain
import SwiftUI

public struct HomeView: View {
    private static let quickPickCount = 6

    @State private var viewModel: HomeViewModel
    private let onSelectTrack: (Track) -> Void

    public init(viewModel: HomeViewModel, onSelectTrack: @escaping (Track) -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectTrack = onSelectTrack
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
                    isLocked: viewModel.isLocked(track)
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
        viewModel: HomeViewModel(repository: SampleTrackListRepository()),
        onSelectTrack: { _ in }
    )
    .preferredColorScheme(.dark)
}
