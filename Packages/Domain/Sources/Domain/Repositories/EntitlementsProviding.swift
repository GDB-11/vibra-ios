import Observation

/// Derechos del usuario compartidos por toda la app. Las vistas los leen para pintar los candados
/// y se actualizan solos al comprar, restaurar o cancelar.
@MainActor
public protocol EntitlementsProviding: AnyObject, Observable {
    /// `nil` hasta la primera lectura o tras cerrar sesión.
    var entitlements: Entitlements? { get }
    func refresh() async
    /// Al cerrar sesión: nada de la cuenta anterior debe verse en la siguiente.
    func clear()
}

extension EntitlementsProviding {
    /// El backend marca lo bloqueado; los derechos del usuario pueden abrirlo después de comprar.
    public func isLocked(_ track: Track) -> Bool {
        track.isLocked && !(entitlements?.unlocks(track) ?? false)
    }

    public func isLocked(_ album: Album) -> Bool {
        album.isLocked && !(entitlements?.unlocks(album) ?? false)
    }
}
