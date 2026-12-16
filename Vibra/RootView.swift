import AuthFeature
import Domain
import Store
import SwiftUI
import WidgetShared

/// Vista raíz: elige la fase de la app y atiende los enlaces del widget.
struct RootView: View {
    let environment: AppEnvironment
    @State private var router = AppRouter()
    /// Álbum cuya miniatura ya está en el App Group.
    @State private var artworkKey: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // ZStack y no Group: así `.task` no se reinicia al cambiar de fase.
        ZStack {
            switch router.phase {
            case .splash:
                SplashView { router.phase = .auth }
            case .auth:
                AuthView(viewModel: AuthViewModel(repository: environment.auth)) {
                    Task {
                        // Puede entrar otra cuenta (p. ej. tras caducar la sesión con la app cerrada).
                        await environment.downloads.removeAll()
                        router.enterApp()
                    }
                }
            case .main:
                MainShell(environment: environment, router: router)
            }
        }
        .preferredColorScheme(.dark)
        .task { await followSession() }
        // Las compras pendientes solo se envían con la sesión iniciada.
        .task(id: router.phase == .main) { await updatePurchaseSession() }
        .task(id: router.phase == .main) { await updateLikes() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await environment.purchases?.appBecameActive() }
        }
        // También se ejecuta al arrancar, así que cierra una Live Activity que hubiera quedado abierta.
        .task(id: LiveActivityRefreshKey(outsideNowPlaying, artworkKey: readyArtworkKey)) {
            await LiveActivityController.sync(with: outsideNowPlaying, artworkKey: readyArtworkKey)
        }
        // También al arrancar: borra lo que el widget mostraba si la app se cerró sonando.
        .task(id: WidgetRefreshKey(outsideNowPlaying, artworkKey: readyArtworkKey)) {
            WidgetController.sync(with: outsideNowPlaying, artworkKey: readyArtworkKey)
        }
        // Una descarga por álbum; al terminar, las dos tareas de arriba vuelven a ejecutarse con la portada.
        .task(id: environment.playback.nowPlaying?.track.albumID) {
            guard let track = environment.playback.nowPlaying?.track else { return }
            let key = await ArtworkController.prepare(for: track)
            // Si cambió el álbum mientras tanto, esta tarea ya no manda.
            guard !Task.isCancelled else { return }
            artworkKey = key
        }
        .onChange(of: router.phase) { previous, phase in
            // Las canciones se pueden buscar en Spotlight solo con la sesión iniciada.
            if phase == .main {
                Task { await TrackSpotlightIndex.refresh(from: environment.tracks) }
            } else if previous == .main {
                // Cierre de sesión o sesión caducada: lo descargado es de esa cuenta.
                Task {
                    await TrackSpotlightIndex.remove()
                    await environment.downloads.removeAll()
                }
            }
        }
        .onOpenURL { handle($0) }
    }

    /// Recupera la sesión guardada y vuelve al acceso si caduca.
    private func followSession() async {
        // Se suscribe antes de restaurar para no perder ningún aviso.
        let expirations = await environment.auth.sessionExpirations()
        if await environment.auth.restoreSession() {
            if router.phase != .main { router.enterApp() }
        } else {
            // La sesión pudo caducar con la app cerrada.
            await TrackSpotlightIndex.remove()
        }
        for await _ in expirations {
            environment.playback.stop()
            router.signOut()
        }
    }

    private func updatePurchaseSession() async {
        if router.phase == .main {
            await environment.purchases?.sessionStarted()
            await environment.entitlements.refresh()
        } else {
            await environment.purchases?.sessionEnded()
            environment.entitlements.clear()
        }
    }

    private func updateLikes() async {
        if router.phase == .main {
            await environment.likes.refresh()
        } else {
            environment.likes.clear()
        }
    }

    /// Lo que muestran el widget y la Live Activity. Una pista terminada sigue en el minirreproductor
    /// para volver a empezar, pero fuera de la app cuenta como detenida: el widget se vacía y la
    /// Live Activity termina.
    private var outsideNowPlaying: NowPlaying? {
        guard let nowPlaying = environment.playback.nowPlaying, !nowPlaying.isFinished else { return nil }
        return nowPlaying
    }

    /// Solo vale la miniatura del álbum que suena: la anterior no se usa mientras llega la nueva.
    private var readyArtworkKey: String? {
        guard let albumID = environment.playback.nowPlaying?.track.albumID, artworkKey == albumID else { return nil }
        return artworkKey
    }

    private func handle(_ url: URL) {
        // El widget nunca se salta el acceso: sin sesión, la app se queda donde está.
        guard url.scheme == VibraDeepLink.scheme,
              url.host() == VibraDeepLink.playerHost,
              router.phase == .main
        else { return }

        // Sin nada abierto no hay reproductor que enseñar: el widget vacío solo abre la app.
        guard environment.playback.nowPlaying != nil else { return }
        router.present(.player)
    }
}

/// Cambia solo cuando merece la pena actualizar la Live Activity: el avance se agrupa
/// en tramos de 10 segundos para no actualizarla cada segundo.
private nonisolated struct LiveActivityRefreshKey: Equatable {
    let trackID: String?
    let isPlaying: Bool?
    let durationSeconds: Int?
    let progressStep: Int?
    let artworkKey: String?

    init(_ nowPlaying: NowPlaying?, artworkKey: String?) {
        trackID = nowPlaying?.track.id
        isPlaying = nowPlaying?.isPlaying
        durationSeconds = nowPlaying?.durationSeconds
        progressStep = nowPlaying.map { $0.elapsedSeconds / 10 }
        self.artworkKey = artworkKey
    }
}

/// Cambia solo con la pista, el estado o la llegada de la portada: el widget tiene un presupuesto
/// de recargas limitado, así que no se recarga con el avance.
private nonisolated struct WidgetRefreshKey: Equatable {
    let trackID: String?
    let isPlaying: Bool?
    let artworkKey: String?

    init(_ nowPlaying: NowPlaying?, artworkKey: String?) {
        trackID = nowPlaying?.track.id
        isPlaying = nowPlaying?.isPlaying
        self.artworkKey = artworkKey
    }
}

#Preview {
    RootView(environment: .sample())
}
