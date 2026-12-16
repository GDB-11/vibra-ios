#if DEMO_STORE
import Domain
import Store
import UIKit

/// Diálogo de compra simulada. Se presenta con UIKit sobre lo que haya en pantalla: se compra
/// desde hojas y desde pantallas completas.
enum DemoPurchaseDialog {
    @MainActor
    static func confirm(_ prompt: DemoPurchasePrompt) async -> Bool {
        guard let presenter = topViewController() else { return false }
        return await withCheckedContinuation { continuation in
            let price = prompt.price.formatted
            let alert = UIAlertController(
                title: String(localized: "Compra de demostración"),
                message: String(localized: "\(prompt.productName)\n\(price)\n\nEs una compra simulada. No se cobrará nada."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: String(localized: "Cancelar"), style: .cancel) { _ in
                continuation.resume(returning: false)
            })
            alert.addAction(UIAlertAction(title: String(localized: "Confirmar"), style: .default) { _ in
                continuation.resume(returning: true)
            })
            presenter.present(alert, animated: true)
        }
    }

    /// `nil` si no hay dónde presentar o ya hay un diálogo abierto: la compra se da por cancelada.
    @MainActor
    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top is UIAlertController ? nil : top
    }
}
#endif
