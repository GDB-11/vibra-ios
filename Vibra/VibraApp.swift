#if DEBUG
import Store
#endif
import SwiftUI

/// Punto de entrada de la app. El objetivo se mantiene delgado:
/// composición, inyección de dependencias y navegación.
@main
struct VibraApp: App {
    private let environment = AppEnvironment.live()

    var body: some Scene {
        WindowGroup {
            RootView(environment: environment)
#if DEBUG
                .task { await StoreProductCheck.run() }
#endif
        }
    }
}
