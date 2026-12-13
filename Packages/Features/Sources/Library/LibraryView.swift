import DesignSystem
import Domain
import SwiftUI

public struct LibraryView: View {
    @State private var viewModel: LibraryViewModel
    private let onSelectPlaylist: (Playlist) -> Void
    private let onSelectTrack: (Track) -> Void

    public init(
        viewModel: LibraryViewModel,
        onSelectPlaylist: @escaping (Playlist) -> Void,
        onSelectTrack: @escaping (Track) -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectPlaylist = onSelectPlaylist
        self.onSelectTrack = onSelectTrack
    }

    public var body: some View {
        VStack(spacing: 12) {
            AeroSegmentedControl(
                segments: [
                    AeroSegment(LibraryViewModel.Section.playlists, title: String(localized: "Listas")),
                    AeroSegment(LibraryViewModel.Section.likes, title: String(localized: "Me gusta")),
                    AeroSegment(LibraryViewModel.Section.history, title: String(localized: "Historial"))
                ],
                selection: $viewModel.section
            )
            .padding(.horizontal, 20)
            .padding(.top, 8)

            sectionContent
                .frame(maxHeight: .infinity)
        }
        .background { AeroBackground() }
        .task { await viewModel.load() }
        .onChange(of: viewModel.section) {
            Task { await viewModel.loadCurrentSection() }
        }
        .onChange(of: viewModel.likesChangeCount) {
            Task { await viewModel.likedTracks.load() }
        }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados nuevos.
            guard old != nil, new != nil else { return }
            Task { await viewModel.load() }
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch viewModel.section {
        case .playlists:
            PagedListView(list: viewModel.playlists, emptyMessage: String(localized: "Aún no tienes listas.")) {
                EmptyView()
            } row: { playlist in
                PlaylistRow(playlist: playlist) {
                    onSelectPlaylist(playlist)
                }
            }
        case .likes:
            PagedListView(
                list: viewModel.likedTracks,
                emptyMessage: String(localized: "Toca el corazón en una canción para guardarla aquí.")
            ) {
                EmptyView()
            } row: { track in
                row(track, subtitle: "\(track.artistName) · \(track.albumTitle)")
            }
        case .history:
            PagedListView(list: viewModel.history, emptyMessage: String(localized: "Aún no has reproducido nada.")) {
                EmptyView()
            } row: { event in
                row(
                    event.track,
                    subtitle: "\(event.track.artistName) · \(event.playedAt.formatted(date: .abbreviated, time: .shortened))"
                )
            }
        }
    }

    private func row(_ track: Track, subtitle: String) -> some View {
        TrackRow(
            leading: .cover(url: track.coverURL, hue: track.artworkHue),
            title: track.title,
            subtitle: subtitle,
            isLocked: track.isLocked,
            trackID: track.id
        ) {
            onSelectTrack(track)
        }
    }
}

#Preview("Con contenido") {
    LibraryView(
        viewModel: LibraryViewModel(repository: SampleLibraryRepository()),
        onSelectPlaylist: { _ in },
        onSelectTrack: { _ in }
    )
    .preferredColorScheme(.dark)
}

#Preview("Vacía") {
    LibraryView(
        viewModel: LibraryViewModel(repository: SampleLibraryRepository(isEmpty: true)),
        onSelectPlaylist: { _ in },
        onSelectTrack: { _ in }
    )
    .preferredColorScheme(.dark)
}
