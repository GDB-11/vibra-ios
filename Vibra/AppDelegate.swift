import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// La canción abierta vive en memoria: si el proceso termina, lo que se ve fuera de la app deja de ser cierto.
    /// iOS no llama aquí si la app ya estaba suspendida; ese caso lo limpia el botón o el siguiente arranque.
    func applicationWillTerminate(_ application: UIApplication) {
        WidgetController.sync(with: nil, artworkKey: nil)
        LiveActivityController.endBeforeTermination()
    }
}
