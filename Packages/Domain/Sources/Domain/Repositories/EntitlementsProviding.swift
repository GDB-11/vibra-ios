import Observation

/// Derechos del usuario compartidos por toda la app. Los candados no se calculan con ellos: los
/// entrega el backend en `isLocked`, y las listas se recargan cuando los derechos cambian.
@MainActor
public protocol EntitlementsProviding: AnyObject, Observable {
    /// `nil` hasta la primera lectura o tras cerrar sesión.
    var entitlements: Entitlements? { get }
    func refresh() async
    /// Al cerrar sesión: nada de la cuenta anterior debe verse en la siguiente.
    func clear()
}
