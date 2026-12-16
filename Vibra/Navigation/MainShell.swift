import DesignSystem
import Domain
import HomeFeature
import LibraryFeature
import PlayerFeature
import SearchFeature
import SettingsFeature
import Store
import StoreKit
import SubscriptionFeature
import SwiftUI

/// Pestañas, barra inferior y presentaciones de la parte autenticada.
struct MainShell: View {
    let environment: AppEnvironment
    @Bindable var router: AppRouter
    @State private var managesSubscription = false
    /// Hoja que se presenta sobre el reproductor, sin cerrarlo.
    @State private var playerSheet: SheetDestination?

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $router.selectedTab) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                        stack(for: tab)
                    }
                }
            }
            .tabViewStyle(.tabBarOnly)

            bottomBar
        }
        .background { AeroBackground() }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .environment(\.trackActions, trackActions { router.sheet = $0 })
        .sheet(item: $router.sheet, onDismiss: { router.sheetDidDismiss() }) { destination in
            sheetContent(destination) { router.sheet = nil }
        }
        .fullScreenCover(item: $router.cover, onDismiss: { router.coverDidDismiss() }) { cover in
            coverContent(cover)
        }
        .onChange(of: environment.playback.issue) { _, issue in
            showLockSheet(for: issue)
        }
    }

    /// Me gusta y menú de las filas de canciones de todas las pantallas.
    private func trackActions(present: @escaping (SheetDestination) -> Void) -> TrackActions {
        let likes = environment.likes
        let downloads = environment.downloads
        return TrackActions(
            isLiked: { likes.isLiked($0) },
            toggleLike: { trackID in Task { await likes.toggle(trackID) } },
            addToPlaylist: { present(.addToPlaylist(trackID: $0, title: $1)) },
            downloadStatus: { downloads.state(for: $0).map(Self.rowStatus) },
            download: { downloads.download(trackID: $0) },
            removeDownload: { downloads.remove(trackID: $0) }
        )
    }

    private static func rowStatus(_ state: DownloadState) -> TrackDownloadStatus {
        switch state {
        case .downloading(let progress): .downloading(progress: progress)
        case .ready: .ready
        case .locked: .locked
        case .failed: .failed
        }
    }

    // MARK: - Pestañas

    private func stack(for tab: AppTab) -> some View {
        let path = Binding(
            get: { router.paths[tab] ?? [] },
            set: { router.paths[tab] = $0 }
        )

        return NavigationStack(path: path) {
            VStack(spacing: 0) {
                header
                root(for: tab)
            }
            .background { AeroBackground() }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .toolbarVisibility(.hidden, for: .tabBar)
            .navigationDestination(for: Route.self) { route in
                destination(for: route)
                    .toolbarVisibility(.hidden, for: .tabBar)
            }
        }
    }

    private var header: some View {
        HStack {
            AeroLogo(size: 36, showsShine: false)
                .accessibilityRepresentation { Text(String(localized: "Vibra")) }
            Spacer()
            let isSubscribed = environment.entitlements.entitlements?.hasActiveSubscription == true
            Button {
                openSubscription()
            } label: {
                AeroBadge(isSubscribed ? String(localized: "Premium") : String(localized: "Gratis"))
            }
            .buttonStyle(.plain)
            .accessibilityHint(
                isSubscribed ? String(localized: "Muestra tu suscripción") : String(localized: "Muestra los planes")
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func root(for tab: AppTab) -> some View {
        switch tab {
        case .home:
            HomeView(
                viewModel: HomeViewModel(
                    catalog: environment.catalog,
                    tracks: environment.tracks,
                    billing: environment.billing,
                    entitlements: environment.entitlements
                ),
                onSelectTrack: { open($0) },
                onSelectAlbum: { router.push(.album(id: $0.id)) },
                onSelectArtist: { router.push(.artist(id: $0.id)) },
                onShowAll: { router.push(.shelf($0)) }
            )
        case .search:
            SearchView(
                viewModel: SearchViewModel(repository: environment.search, entitlements: environment.entitlements),
                onSelectTrack: { open($0) },
                onSelectAlbum: { router.push(.album(id: $0.id)) },
                onSelectArtist: { router.push(.artist(id: $0.id)) }
            )
        case .library:
            LibraryView(onSelectSection: { router.push(.librarySection($0)) })
        case .account:
            AccountView(
                viewModel: AccountViewModel(
                    auth: environment.auth,
                    billing: environment.billing,
                    entitlements: environment.entitlements
                ),
                onOpenSubscription: { openSubscription() },
                onCancelSubscription: { managesSubscription = true },
                onSignOut: {
                    environment.playback.stop()
                    router.signOut()
                }
            )
            .manageSubscription(isPresented: $managesSubscription, environment: environment)
            .onChange(of: managesSubscription) { _, isPresented in
                // Al cerrar la hoja se revisa la renovación: si se desactivó, se comunica al backend.
                guard !isPresented else { return }
                Task { await environment.purchases?.appBecameActive() }
            }
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .album(let id):
            AlbumDetailView(
                viewModel: AlbumDetailViewModel(
                    albumID: id,
                    catalog: environment.catalog,
                    entitlements: environment.entitlements
                ),
                onSelectTrack: { open($0) },
                onPlayQueue: { play(queue: $0) },
                onBuyAlbum: { router.sheet = .albumPurchase($0) }
            )
        case .artist(let id):
            ArtistView(
                viewModel: ArtistViewModel(artistID: id, catalog: environment.catalog, entitlements: environment.entitlements),
                onSelectAlbum: { router.push(.album(id: $0.id)) }
            )
        case .shelf(let shelf):
            ShelfView(
                viewModel: ShelfViewModel(
                    shelf: shelf,
                    catalog: environment.catalog,
                    tracks: environment.tracks,
                    billing: environment.billing,
                    entitlements: environment.entitlements
                ),
                onSelectTrack: { open($0) },
                onSelectAlbum: { router.push(.album(id: $0.id)) },
                onSelectArtist: { router.push(.artist(id: $0.id)) }
            )
        case .librarySection(let section):
            LibrarySectionView(
                viewModel: LibraryViewModel(
                    section: section,
                    repository: environment.library,
                    billing: environment.billing,
                    catalog: environment.catalog,
                    tracks: environment.tracks,
                    likes: environment.likes,
                    entitlements: environment.entitlements,
                    downloads: environment.downloads
                ),
                onSelectPlaylist: { router.push(.playlist(id: $0.id)) },
                onSelectTrack: { open($0) },
                onPlayQueue: { play(queue: $0) },
                onSelectAlbum: { router.push(.album(id: $0.id)) },
                onOpenSubscription: { openSubscription() }
            )
        case .playlist(let id):
            PlaylistDetailView(
                viewModel: PlaylistDetailViewModel(
                    playlistID: id,
                    repository: environment.library,
                    entitlements: environment.entitlements
                ),
                onSelectTrack: { open($0) },
                onPlayQueue: { play(queue: $0) },
                onDeleted: { router.pop(.playlist(id: id)) }
            )
        }
    }

    // MARK: - Barra inferior

    private var bottomBar: some View {
        VStack(spacing: 8) {
            PlaybackErrorBanner(issue: environment.playback.issue) {
                environment.playback.clearIssue()
            }
            .padding(.horizontal, 12)
            if let message = environment.likes.errorMessage {
                NoticeBanner(message, isError: true) { environment.likes.dismissError() }
                    .padding(.horizontal, 12)
            }
            if let message = environment.downloads.errorMessage {
                NoticeBanner(message, isError: true) { environment.downloads.dismissError() }
                    .padding(.horizontal, 12)
            }
            if let nowPlaying = environment.playback.nowPlaying {
                MiniPlayerView(
                    nowPlaying: nowPlaying,
                    onOpen: { router.present(.player) },
                    onTogglePlayPause: { environment.playback.togglePlayPause() }
                )
                .padding(.horizontal, 12)
            }
            AeroTabBar(selection: $router.selectedTab) { tab in
                // Tocar la pestaña activa vuelve a su pantalla inicial.
                router.paths[tab] = []
            }
        }
        .padding(.top, 6)
    }

    // MARK: - Presentaciones

    /// Insignia, Cuenta y Biblioteca entran por aquí: `SubscriptionEntryView` consulta los derechos
    /// y elige entre el muro de pago y el estado de la suscripción.
    private func openSubscription() {
        router.present(.subscription)
    }

    /// Siempre se pide la reproducción: quién puede oír qué lo decide el backend.
    private func open(_ track: Track) {
        environment.playback.play(track, isPreview: false)
        router.present(.player)
    }

    private func play(queue tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        environment.playback.play(queue: tracks)
        router.present(.player)
    }

    /// Un `403` cambia el reproductor por la hoja de bloqueo.
    private func showLockSheet(for issue: PlaybackIssue?) {
        guard case .locked(let track, let hasPreview) = issue else { return }
        environment.playback.clearIssue()
        router.present(sheet: .lockedTrack(track, hasPreview: hasPreview))
    }

    private func sheetContent(
        _ destination: SheetDestination,
        onCloseAddToPlaylist: @escaping () -> Void
    ) -> some View {
        Group {
            switch destination {
            case .lockedTrack(let track, let hasPreview):
                lockedContent(for: track, hasPreview: hasPreview)
            case .albumPurchase(let album):
                AlbumPurchaseView(
                    viewModel: AlbumPurchaseViewModel(
                        album: album,
                        billing: environment.billing,
                        entitlements: environment.entitlements
                    ),
                    onSubscribe: { router.present(.paywall) },
                    onClose: { router.sheet = nil }
                )
            case .addToPlaylist(let trackID, let title):
                AddToPlaylistView(
                    viewModel: AddToPlaylistViewModel(trackID: trackID, repository: environment.library),
                    trackTitle: title,
                    onClose: onCloseAddToPlaylist
                )
            }
        }
        .presentationDetents([.height(540), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            LinearGradient(
                colors: [Theme.ocean.opacity(0.92), Theme.shadow.opacity(0.96)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func lockedContent(for track: Track, hasPreview: Bool) -> some View {
        LockedContentView(
            viewModel: LockedContentViewModel(
                track: track,
                hasPreview: hasPreview,
                billing: environment.billing,
                entitlements: environment.entitlements
            ),
            onPlayPreview: {
                environment.playback.play(track, isPreview: true)
                router.present(.player)
            },
            onSubscribe: { router.present(.paywall) },
            onClose: { router.sheet = nil }
        )
    }

    @ViewBuilder
    private func coverContent(_ cover: Cover) -> some View {
        switch cover {
        case .player:
            PlayerView(
                viewModel: PlayerViewModel(playback: environment.playback, likes: environment.likes),
                onMinimize: { router.cover = nil }
            )
            .environment(\.trackActions, trackActions { playerSheet = $0 })
            // El aviso de la barra inferior queda tapado por el reproductor.
            .safeAreaInset(edge: .bottom) {
                if let message = environment.downloads.errorMessage {
                    NoticeBanner(message, isError: true) { environment.downloads.dismissError() }
                        .padding(.horizontal, 20)
                }
            }
            .sheet(item: $playerSheet) { destination in
                sheetContent(destination) { playerSheet = nil }
            }
            .onDisappear { playerSheet = nil }
        case .subscription:
            SubscriptionEntryView(
                viewModel: SubscriptionEntryViewModel(entitlements: environment.entitlements),
                makePaywall: {
                    PaywallViewModel(billing: environment.billing, entitlements: environment.entitlements)
                },
                onClose: { router.cover = nil }
            )
        case .paywall:
            PaywallView(
                viewModel: PaywallViewModel(billing: environment.billing, entitlements: environment.entitlements),
                onClose: { router.cover = nil }
            )
        }
    }
}

private extension View {
    /// La hoja de Apple o, con `DEMO_STORE`, la de la tienda simulada.
    func manageSubscription(isPresented: Binding<Bool>, environment: AppEnvironment) -> some View {
        #if DEMO_STORE
        sheet(isPresented: isPresented) {
            DemoManageSubscriptionView(
                viewModel: DemoManageSubscriptionViewModel(
                    billing: environment.billing,
                    entitlements: environment.entitlements
                ),
                onClose: { isPresented.wrappedValue = false }
            )
        }
        #else
        manageSubscriptionsSheet(isPresented: isPresented)
        #endif
    }
}
