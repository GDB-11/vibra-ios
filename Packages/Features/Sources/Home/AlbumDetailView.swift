import DesignSystem
import Domain
import SwiftUI

public struct AlbumDetailView: View {
    @State private var viewModel: AlbumDetailViewModel
    private let onSelectTrack: (Track) -> Void
    private let onPlayQueue: ([Track]) -> Void
    private let onBuyAlbum: (Album) -> Void

    public init(
        viewModel: AlbumDetailViewModel,
        onSelectTrack: @escaping (Track) -> Void,
        onPlayQueue: @escaping ([Track]) -> Void,
        onBuyAlbum: @escaping (Album) -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectTrack = onSelectTrack
        self.onPlayQueue = onPlayQueue
        self.onBuyAlbum = onBuyAlbum
    }

    public var body: some View {
        AsyncContentView(
            value: viewModel.state.value,
            hasFailed: viewModel.state.hasFailed,
            errorMessage: viewModel.loadErrorMessage
        ) {
            await viewModel.load()
        } content: { content in
            ScrollView {
                VStack(spacing: 16) {
                    header(content.album)
                    actions(content)
                    LazyVStack(spacing: 1) {
                        ForEach(content.tracks) { track in
                            TrackRow(
                                leading: .number(track.number),
                                title: track.title,
                                duration: track.durationSeconds.formattedAsTrackTime,
                                isLocked: track.isLocked,
                                trackID: track.id
                            ) {
                                onSelectTrack(track)
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
        }
        .background {
            AeroBackground(tint: viewModel.state.value.map { Color.artworkTint(hue: $0.album.artworkHue) } ?? Theme.glow)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados nuevos.
            guard old != nil, new != nil else { return }
            Task { await viewModel.load() }
        }
    }

    private func header(_ album: Album) -> some View {
        VStack(spacing: 14) {
            CoverArtView(
                url: album.covers.url(minWidth: 600),
                hue: album.artworkHue,
                cornerRadius: 18,
                caption: album.covers.isEmpty ? String(localized: "PORTADA DEL ÁLBUM\n\(album.title)") : nil
            )
            .frame(width: 180, height: 180)
            .shadow(color: Theme.shadow.opacity(0.5), radius: 17, y: 12)

            VStack(spacing: 4) {
                Text(album.title)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(verbatim: "\(album.artistName) · \(album.year) · \(String(localized: "\(album.trackCount) canciones"))")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func actions(_ content: AlbumDetailContent) -> some View {
        VStack(spacing: 10) {
            if viewModel.canPlay {
                PlayShuffleButtons(
                    onPlay: { onPlayQueue(viewModel.queue(shuffled: false)) },
                    onShuffle: { onPlayQueue(viewModel.queue(shuffled: true)) }
                )
            }

            if content.album.isLocked {
                Button {
                    onBuyAlbum(content.album)
                } label: {
                    Text(String(localized: "Comprar \(content.album.price.formatted)"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(AeroSecondaryButtonStyle())
            }
        }
    }
}

#Preview {
    NavigationStack {
        AlbumDetailView(
            viewModel: AlbumDetailViewModel(
                albumID: "rof",
                catalog: SampleCatalogRepository()
            ),
            onSelectTrack: { _ in },
            onPlayQueue: { _ in },
            onBuyAlbum: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}
