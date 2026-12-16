#if DEBUG
import Store
#endif
import AppIntents
import Domain
import Persistence
import SwiftUI

/// Punto de entrada de la app. El objetivo se mantiene delgado:
/// composición, inyección de dependencias y navegación.
@main
struct VibraApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let environment: AppEnvironment

    init() {
        let environment = AppEnvironment.live()
        self.environment = environment
        // Aquí y no en una vista: un atajo puede arrancar la app sin mostrar ninguna.
        AppDependencyManager.shared.add(dependency: environment)
        let surfaceControls = PlaybackSurfaceHandler.live(playback: environment.playback)
        AppDependencyManager.shared.add(dependency: surfaceControls)
    }

    var body: some Scene {
        WindowGroup {
            RootView(environment: environment)
#if DEBUG
                .task { await StoreProductCheck.run() }
#endif
        }
        // El sistema abre la app en segundo plano cuando termina una descarga.
        .backgroundTask(.urlSession(DownloadService.sessionIdentifier)) { [downloads = environment.downloads] in
            await downloads.handleBackgroundEvents()
        }
    }
}
