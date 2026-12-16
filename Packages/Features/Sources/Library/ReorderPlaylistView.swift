import DesignSystem
import Domain
import SwiftUI

/// Hoja para cambiar el orden de las canciones de una lista, arrastrándolas.
struct ReorderPlaylistView: View {
    let viewModel: ReorderPlaylistViewModel
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            AsyncContentView(
                value: viewModel.state.value,
                hasFailed: viewModel.state.hasFailed,
                errorMessage: viewModel.loadError?.libraryMessage
            ) {
                await viewModel.load()
            } content: { entries in
                List {
                    ForEach(entries) { entry in
                        row(entry.track)
                    }
                    .onMove { source, destination in
                        guard let index = source.first else { return }
                        Task { await viewModel.move(from: index, to: destination) }
                    }
                    .moveDisabled(viewModel.isSaving)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(.active))
            }
            .safeAreaInset(edge: .bottom) {
                if let message = viewModel.errorMessage {
                    NoticeBanner(message, isError: true) { viewModel.dismissError() }
                        .padding(.horizontal, 20)
                }
            }
            .background { AeroBackground() }
            .navigationTitle(String(localized: "Reordenar canciones"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Listo"), action: onClose)
                        .disabled(viewModel.isSaving)
                }
            }
        }
        .interactiveDismissDisabled(viewModel.isSaving)
        .task { await viewModel.load() }
    }

    private func row(_ track: Track) -> some View {
        HStack(spacing: 12) {
            CoverArtView(url: track.coverURL, hue: track.artworkHue, cornerRadius: 9)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(track.artistName)
                    .font(.caption)
                    .foregroundStyle(Theme.tertiaryText)
            }
            .lineLimit(1)
        }
        .listRowBackground(Color.clear)
    }
}
