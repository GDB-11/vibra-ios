import DesignSystem
import Domain
import SwiftUI

public struct AddToPlaylistView: View {
    @State private var viewModel: AddToPlaylistViewModel
    private let trackTitle: String
    private let onClose: () -> Void

    public init(viewModel: AddToPlaylistViewModel, trackTitle: String, onClose: @escaping () -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.trackTitle = trackTitle
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text(String(localized: "Añadir a una lista"))
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(trackTitle)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            .padding(.top, 24)
            .padding(.horizontal, 20)

            HStack(spacing: 10) {
                AeroTextField(String(localized: "Nombre de la lista nueva"), text: $viewModel.newName, isCapsule: true)
                Button(String(localized: "Crear")) {
                    Task {
                        if await viewModel.createAndAdd() { onClose() }
                    }
                }
                .buttonStyle(AeroSecondaryButtonStyle())
                .fixedSize()
                .disabled(!viewModel.canCreate)
            }
            .padding(.horizontal, 20)

            if let message = viewModel.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.error)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }

            PagedListView(list: viewModel.playlists, emptyMessage: String(localized: "Aún no tienes listas.")) {
                EmptyView()
            } row: { playlist in
                PlaylistRow(playlist: playlist) {
                    Task {
                        if await viewModel.add(to: playlist.id) { onClose() }
                    }
                }
                .disabled(viewModel.isWorking)
            }
            .frame(maxHeight: .infinity)
        }
        .task { await viewModel.playlists.load() }
    }
}

#Preview {
    AddToPlaylistView(
        viewModel: AddToPlaylistViewModel(trackID: "itit-0", repository: SampleLibraryRepository()),
        trackTitle: "Is This It",
        onClose: {}
    )
    .background { AeroBackground() }
    .preferredColorScheme(.dark)
}
