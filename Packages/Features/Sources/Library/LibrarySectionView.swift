import DesignSystem
import Domain
import SwiftUI

/// Una sección de la Biblioteca en su propia pantalla.
public struct LibrarySectionView: View {
    @State private var viewModel: LibraryViewModel
    @State private var isCreatingPlaylist = false
    @State private var newPlaylistName = ""
    private let onSelectPlaylist: (Playlist) -> Void
    private let onSelectTrack: (Track) -> Void
    private let onPlayQueue: ([Track]) -> Void
    private let onSelectAlbum: (Album) -> Void
    private let onOpenSubscription: () -> Void

    public init(
        viewModel: LibraryViewModel,
        onSelectPlaylist: @escaping (Playlist) -> Void,
        onSelectTrack: @escaping (Track) -> Void,
        onPlayQueue: @escaping ([Track]) -> Void,
        onSelectAlbum: @escaping (Album) -> Void,
        onOpenSubscription: @escaping () -> Void
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectPlaylist = onSelectPlaylist
        self.onSelectTrack = onSelectTrack
        self.onPlayQueue = onPlayQueue
        self.onSelectAlbum = onSelectAlbum
        self.onOpenSubscription = onOpenSubscription
    }

    public var body: some View {
        VStack(spacing: 12) {
            if viewModel.canPlaySection {
                PlayShuffleButtons(
                    isLoading: viewModel.queueLoader.isLoading,
                    onPlay: { play(shuffled: false) },
                    onShuffle: { play(shuffled: true) }
                )
                .padding(.horizontal, 20)
            }
            if let message = viewModel.createErrorMessage {
                NoticeBanner(message, isError: true) { viewModel.dismissCreateError() }
                    .padding(.horizontal, 20)
            }
            if let error = viewModel.queueLoader.error {
                NoticeBanner(error.libraryMessage, isError: true) { viewModel.queueLoader.cancel() }
                    .padding(.horizontal, 20)
            }

            sectionContent
                .frame(maxHeight: .infinity)
        }
        .padding(.top, 8)
        .background { AeroBackground() }
        .navigationTitle(viewModel.section.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.section == .playlists {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "Crear lista"), systemImage: "plus", action: startCreatingPlaylist)
                        .disabled(viewModel.isCreatingPlaylist)
                }
            }
        }
        .alert(String(localized: "Nueva lista"), isPresented: $isCreatingPlaylist) {
            TextField(String(localized: "Nombre de la lista"), text: $newPlaylistName)
            Button(String(localized: "Cancelar"), role: .cancel) {}
            Button(String(localized: "Crear")) {
                let name = newPlaylistName
                Task {
                    if let playlist = await viewModel.createPlaylist(named: name) {
                        onSelectPlaylist(playlist)
                    }
                }
            }
            .disabled(!viewModel.canCreatePlaylist(named: newPlaylistName))
        }
        .task { await viewModel.loadCurrentSection() }
        .task(id: viewModel.playableCheckID) { await viewModel.findPlayableTracks() }
        .onDisappear { viewModel.queueLoader.cancel() }
        .onChange(of: viewModel.likesChangeCount) {
            guard viewModel.section == .likes else { return }
            Task { await viewModel.likedTracks.load() }
        }
        .onChange(of: viewModel.currentEntitlements) { old, new in
            // Tras comprar, restaurar o cancelar, el backend devuelve los candados nuevos.
            guard old != nil, new != nil else { return }
            Task { await viewModel.loadCurrentSection() }
        }
    }

    private func startCreatingPlaylist() {
        newPlaylistName = ""
        isCreatingPlaylist = true
    }

    private func play(shuffled: Bool) {
        Task {
            if let tracks = await viewModel.queue(shuffled: shuffled) {
                onPlayQueue(tracks)
            }
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch viewModel.section {
        case .playlists:
            PagedListView(
                list: viewModel.playlists,
                emptyMessage: String(localized: "Aún no tienes listas."),
                emptyAction: (title: String(localized: "Crear lista"), perform: startCreatingPlaylist)
            ) {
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
                    subtitle: "\(event.track.artistName) · \(event.playedAt.displayDateTime())"
                )
            }
        case .purchases:
            purchasesContent
        case .downloads:
            downloadsContent
        }
    }

    private var downloadsContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                let tracks = viewModel.downloadedTracks
                if tracks.isEmpty {
                    EmptyStateView(String(localized: "Descarga una canción desde su menú para escucharla sin conexión."))
                }
                ForEach(tracks) { track in
                    row(track, subtitle: "\(track.artistName) · \(track.albumTitle)")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
    }

    private var purchasesContent: some View {
        let current = viewModel.subscriptionEntitlements
        let hasSubscription = current?.hasActiveSubscription == true
        let hasNeverSubscribed = current != nil && current?.subscription == nil

        return VStack(spacing: 10) {
            VStack(spacing: 10) {
                if let current {
                    subscriptionCard(current)
                } else if viewModel.subscriptionFailed {
                    RetryMessage(message: String(localized: "No se pudo cargar tu suscripción.")) {
                        await viewModel.loadSubscription()
                    }
                }
                SectionTitle(String(localized: "Mis compras"))
            }
            .padding(.horizontal, 20)

            PagedListView(
                list: viewModel.purchases,
                emptyMessage: hasNeverSubscribed
                    ? String(localized: "No tienes compras ni suscripción.")
                    : String(localized: "Aún no has comprado pistas ni álbumes."),
                // El muro de pago solo se ofrece a quien no tiene una suscripción activa.
                emptyAction: current != nil && !hasSubscription
                    ? (title: String(localized: "Ver planes"), perform: onOpenSubscription)
                    : nil
            ) {
                EmptyView()
            } row: { item in
                purchasedRow(item)
            }
        }
    }

    private func subscriptionCard(_ entitlements: Entitlements) -> some View {
        let summary = SubscriptionSummary(entitlements: entitlements)
        let plan: String? = entitlements.subscription.map {
            switch $0.interval {
            case .monthly: String(localized: "Plan mensual")
            case .annual: String(localized: "Plan anual")
            }
        }

        return Button(action: onOpenSubscription) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.title)
                        .font(.callout.bold())
                        .foregroundStyle(.white)
                    if let plan {
                        Text(plan)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    if let detail = summary.detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .aeroCard(.subtle, cornerRadius: 16)
        .accessibilityHint(
            entitlements.hasActiveSubscription
                ? String(localized: "Muestra tu suscripción")
                : String(localized: "Muestra los planes")
        )
    }

    @ViewBuilder
    private func purchasedRow(_ item: PurchasedItem) -> some View {
        switch item {
        case .album(let album):
            TrackRow(
                leading: .cover(url: album.covers.url(minWidth: 300), hue: album.artworkHue),
                title: album.title,
                subtitle: String(localized: "Álbum · \(album.artistName)"),
                isLocked: album.isLocked
            ) {
                onSelectAlbum(album)
            }
        case .track(let track):
            row(track, subtitle: String(localized: "Pista · \(track.artistName)"))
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
            viewModel.queueLoader.cancel()
            onSelectTrack(track)
        }
    }
}

#Preview("Con contenido") {
    NavigationStack {
        LibrarySectionView(
            viewModel: LibraryViewModel(
                section: .history,
                repository: SampleLibraryRepository(),
                billing: SampleBillingRepository(),
                catalog: SampleCatalogRepository(),
                tracks: SampleTrackListRepository()
            ),
            onSelectPlaylist: { _ in },
            onSelectTrack: { _ in },
            onPlayQueue: { _ in },
            onSelectAlbum: { _ in },
            onOpenSubscription: {}
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Vacía") {
    NavigationStack {
        LibrarySectionView(
            viewModel: LibraryViewModel(
                section: .history,
                repository: SampleLibraryRepository(isEmpty: true),
                billing: SampleBillingRepository(),
                catalog: SampleCatalogRepository(),
                tracks: SampleTrackListRepository()
            ),
            onSelectPlaylist: { _ in },
            onSelectTrack: { _ in },
            onPlayQueue: { _ in },
            onSelectAlbum: { _ in },
            onOpenSubscription: {}
        )
    }
    .preferredColorScheme(.dark)
}
