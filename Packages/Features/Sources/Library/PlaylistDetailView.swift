import DesignSystem
import Domain
import SwiftUI

public struct PlaylistDetailView: View {
    @State private var viewModel: PlaylistDetailViewModel
    private let onSelectTrack: (Track) -> Void
    private let onPlayQueue: ([Track]) -> Void
    private let onDeleted: () -> Void
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var confirmsDelete = false
    @State private var reordering: ReorderPlaylistViewModel?

    public init(
        viewModel: PlaylistDetailViewModel,
        onSelectTrack: @escaping (Track) -> Void,
        onPlayQueue: @escaping ([Track]) -> Void,
        onDeleted: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectTrack = onSelectTrack
        self.onPlayQueue = onPlayQueue
        self.onDeleted = onDeleted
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
        .toolbar {
            if let playlist = viewModel.state.value {
                ToolbarItem(placement: .topBarTrailing) {
                    optionsMenu(playlist)
                }
            }
        }
        .alert(String(localized: "Renombrar lista"), isPresented: $isRenaming) {
            TextField(String(localized: "Nombre de la lista"), text: $newName)
            Button(String(localized: "Cancelar"), role: .cancel) {}
            Button(String(localized: "Guardar")) {
                let name = newName
                Task { await viewModel.rename(to: name) }
            }
            .disabled(!viewModel.canRename(to: newName))
        }
        .confirmationDialog(
            String(localized: "¿Eliminar esta lista?"),
            isPresented: $confirmsDelete,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Eliminar lista"), role: .destructive) {
                Task {
                    if await viewModel.delete() { onDeleted() }
                }
            }
            Button(String(localized: "Cancelar"), role: .cancel) {}
        } message: {
            Text(String(localized: "Esta acción no se puede deshacer."))
        }
        .sheet(item: $reordering, onDismiss: { Task { await viewModel.load() } }) { reorderViewModel in
            ReorderPlaylistView(viewModel: reorderViewModel, onClose: { reordering = nil })
        }
        .task { await viewModel.load() }
        .task(id: viewModel.playableCheckID) { await viewModel.findPlayableTracks() }
        .onDisappear { viewModel.queueLoader.cancel() }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados nuevos.
            guard old != nil, new != nil else { return }
            Task { await viewModel.load() }
        }
    }

    private func optionsMenu(_ playlist: Playlist) -> some View {
        Menu {
            Button {
                newName = playlist.name
                isRenaming = true
            } label: {
                Label(String(localized: "Renombrar"), systemImage: "pencil")
            }
            if playlist.trackCount > 1 {
                Button {
                    reordering = viewModel.makeReorderViewModel()
                } label: {
                    Label(String(localized: "Reordenar canciones"), systemImage: "arrow.up.arrow.down")
                }
            }
            Divider()
            Button(role: .destructive) {
                confirmsDelete = true
            } label: {
                Label(String(localized: "Eliminar lista"), systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .disabled(viewModel.isEditing)
        .accessibilityLabel(String(localized: "Opciones de la lista"))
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
            if let message = viewModel.editErrorMessage {
                NoticeBanner(message, isError: true) { viewModel.dismissEditError() }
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
            onPlayQueue: { _ in },
            onDeleted: {}
        )
    }
    .preferredColorScheme(.dark)
}
