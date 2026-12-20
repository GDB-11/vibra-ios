import DesignSystem
import Domain
import SwiftUI

public struct PlayerView: View {
    @State private var viewModel: PlayerViewModel
    private let onMinimize: () -> Void

    public init(viewModel: PlayerViewModel, onMinimize: @escaping () -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onMinimize = onMinimize
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar
            PlaybackErrorBanner(issue: viewModel.issue, onDismiss: { viewModel.dismissIssue() })
                .padding(.horizontal, 20)
                .padding(.top, 10)
            if let message = viewModel.likeErrorMessage {
                NoticeBanner(message, isError: true) { viewModel.dismissLikeError() }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }
            if let nowPlaying = viewModel.nowPlaying {
                ScrollView {
                    content(nowPlaying)
                        .padding(.horizontal, 30)
                        .containerRelativeFrame(.vertical, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                EmptyStateView(String(localized: "No hay nada en reproducción."))
                    .frame(maxHeight: .infinity)
            }
        }
        .background {
            AeroBackground(
                tint: viewModel.nowPlaying.map { Color.artworkTint(hue: $0.track.artworkHue) } ?? Theme.glow
            )
        }
    }

    private var topBar: some View {
        HStack {
            AeroCircleButton(
                systemImage: "chevron.down",
                accessibilityLabel: String(localized: "Minimizar reproductor"),
                action: onMinimize
            )
            Spacer()
            Text(String(localized: "Reproduciendo"))
                .font(.caption.bold())
                .textCase(.uppercase)
                .kerning(1)
                .foregroundStyle(Theme.secondaryText)
            Spacer()
            AeroCircleButton(
                systemImage: viewModel.isCurrentTrackLiked ? "heart.fill" : "heart",
                accessibilityLabel: viewModel.isCurrentTrackLiked
                    ? String(localized: "Quitar de Me gusta")
                    : String(localized: "Me gusta")
            ) {
                Task { await viewModel.toggleLikeCurrentTrack() }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func content(_ nowPlaying: NowPlaying) -> some View {
        VStack(spacing: 22) {
            CoverArtView(
                url: nowPlaying.track.coverURL,
                hue: nowPlaying.track.artworkHue,
                cornerRadius: 22,
                caption: String(localized: "PORTADA DEL ÁLBUM\n\(nowPlaying.track.albumTitle)")
            )
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 270)
            .shadow(color: Theme.shadow.opacity(0.6), radius: 24, y: 18)

            VStack(spacing: 5) {
                if nowPlaying.isPreview {
                    AeroBadge(String(localized: "Vista previa de 30 s"))
                        .padding(.bottom, 6)
                }
                Text(nowPlaying.track.title)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Text(verbatim: "\(nowPlaying.track.artistName) — \(nowPlaying.track.albumTitle)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .multilineTextAlignment(.center)

            progressSection(viewModel.displayedNowPlaying ?? nowPlaying)

            controls(isPlaying: nowPlaying.isPlaying)

            TrackActionButtons(
                trackID: nowPlaying.track.id,
                title: nowPlaying.track.title,
                canDownload: !nowPlaying.track.isLocked && !nowPlaying.isPreview
            )
        }
        .padding(.vertical, 20)
    }

    private func progressSection(_ displayed: NowPlaying) -> some View {
        VStack(spacing: 0) {
            AeroScrubber(
                progress: displayed.progress,
                accessibilityValue: String(
                    localized: "\(displayed.elapsedSeconds.formattedAsTrackTime) de \(displayed.durationSeconds.formattedAsTrackTime)"
                ),
                onScrub: { viewModel.scrub(toFraction: $0) },
                onCommit: { viewModel.endScrub() },
                onCancel: { viewModel.cancelScrub() },
                onIncrement: { viewModel.seekForward() },
                onDecrement: { viewModel.seekBackward() }
            )
            .disabled(!viewModel.canSeek)
            // Un arrastre a medias no debe pasar a la pista siguiente.
            .id(displayed.track.id)
            HStack {
                Text(displayed.elapsedSeconds.formattedAsTrackTime)
                Spacer()
                Text(verbatim: "-\(displayed.remainingSeconds.formattedAsTrackTime)")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.tertiaryText)
            .accessibilityHidden(true)
        }
    }

    private func controls(isPlaying: Bool) -> some View {
        HStack(spacing: 28) {
            if viewModel.hasQueue {
                AeroCircleButton(
                    systemImage: "backward.fill",
                    accessibilityLabel: String(localized: "Canción anterior"),
                    action: { viewModel.skipToPrevious() }
                )
            }
            AeroOrbButton(
                systemImage: isPlaying ? "pause.fill" : "play.fill",
                size: 70,
                accessibilityLabel: isPlaying ? String(localized: "Pausar") : String(localized: "Reproducir"),
                action: { viewModel.togglePlayPause() }
            )
            if viewModel.hasQueue {
                AeroCircleButton(
                    systemImage: "forward.fill",
                    accessibilityLabel: String(localized: "Canción siguiente"),
                    action: { viewModel.skipToNext() }
                )
            }
        }
    }
}

#Preview("Pista completa") {
    PlayerView(
        viewModel: PlayerViewModel(
            playback: SamplePlaybackController(
                nowPlaying: SampleData.tracks.first.map { SamplePlaybackController.sample($0) }
            ),
            likes: LikesStore(repository: SampleLibraryRepository())
        ),
        onMinimize: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Con cola") {
    PlayerView(
        viewModel: PlayerViewModel(
            playback: SamplePlaybackController(
                nowPlaying: SampleData.tracks.first.map { SamplePlaybackController.sample($0) },
                hasQueue: true
            ),
            likes: LikesStore(repository: SampleLibraryRepository())
        ),
        onMinimize: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Vista previa de 30 s") {
    PlayerView(
        viewModel: PlayerViewModel(
            playback: SamplePlaybackController(
                nowPlaying: SampleData.tracks.last.map { SamplePlaybackController.sample($0, isPreview: true) }
            ),
            likes: LikesStore(repository: SampleLibraryRepository())
        ),
        onMinimize: {}
    )
    .preferredColorScheme(.dark)
}
