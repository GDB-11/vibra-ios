import DesignSystem
import Domain
import SwiftUI

public struct PlaylistDetailView: View {
    @State private var viewModel: PlaylistDetailViewModel
    private let onSelectTrack: (Track) -> Void
    private let onPlayQueue: ([Track]) -> Void

    public init(
        viewModel: PlaylistDetailViewModel,
        onSelectTrack: @escaping (Track) -> Void,
        onPlayQueue: @escaping ([Track]) -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectTrack = onSelectTrack
        self.onPlayQueue = onPlayQueue
    }

    public var body: some View {
        AsyncContentView(
            value: viewModel.state.value,
            hasFailed: viewModel.state.hasFailed,
            errorMessage: viewModel.loadErrorMessage
        ) {
            await viewModel.load()
        } content: { playlist in
            PagedListView(list: viewModel.entries, emptyMessage: String(localized: "Esta lista está vacía.")) {
                header(playlist)
            } row: { entry in
                TrackRow(
                    leading: .cover(url: entry.track.coverURL, hue: entry.track.artworkHue),
                    title: entry.track.title,
                    subtitle: entry.track.albumTitle,
                    duration: entry.track.durationSeconds.formattedAsTrackTime,
                    isLocked: entry.track.isLocked,
                    trackID: entry.track.id,
                    onRemoveFromPlaylist: { Task { await viewModel.remove(entry) } }
                ) {
                    viewModel.queueLoader.cancel()
                    onSelectTrack(entry.track)
                }
            }
        }
        .background {
            AeroBackground(tint: viewModel.state.value.map { Color.artworkTint(hue: $0.artworkHue) } ?? Theme.glow)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .task(id: viewModel.playableCheckID) { await viewModel.findPlayableTracks() }
        .onDisappear { viewModel.queueLoader.cancel() }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados nuevos.
            guard old != nil, new != nil else { return }
            Task { await viewModel.load() }
        }
    }

    private func header(_ playlist: Playlist) -> some View {
        VStack(spacing: 16) {
            CoverArtPlaceholder(hue: playlist.artworkHue, cornerRadius: 18)
                .frame(width: 170, height: 170)
                .shadow(color: Theme.shadow.opacity(0.5), radius: 17, y: 12)

            VStack(spacing: 4) {
                Text(playlist.name)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(String(localized: "\(playlist.trackCount) canciones"))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }

            if viewModel.canPlay {
                PlayShuffleButtons(
                    isLoading: viewModel.queueLoader.isLoading,
                    onPlay: { play(shuffled: false) },
                    onShuffle: { play(shuffled: true) }
                )
            }
            if let message = viewModel.removeErrorMessage {
                NoticeBanner(message, isError: true) { viewModel.dismissRemoveError() }
            }
            if let error = viewModel.queueLoader.error {
                NoticeBanner(error.libraryMessage, isError: true) { viewModel.queueLoader.cancel() }
            }
        }
    }

    private func play(shuffled: Bool) {
        Task {
            if let tracks = await viewModel.queue(shuffled: shuffled) {
                onPlayQueue(tracks)
            }
        }
    }
}

#Preview {
    NavigationStack {
        PlaylistDetailView(
            viewModel: PlaylistDetailViewModel(playlistID: "indie", repository: SampleLibraryRepository()),
            onSelectTrack: { _ in },
            onPlayQueue: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}
