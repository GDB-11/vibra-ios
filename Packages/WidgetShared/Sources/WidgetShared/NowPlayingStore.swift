import Foundation

/// App Group que comparten la app y la extensión de widgets.
public enum AppGroup {
    public static let identifier = "group.vibra.Vibra"
}

/// Identificador del widget «Reproduciendo ahora», para recargarlo desde la app.
public enum NowPlayingWidgetKind {
    public static let value = "NowPlayingWidget"
}

/// Guarda en el App Group lo que suena para que el widget lo lea.
/// La app escribe y la extensión solo lee.
public struct NowPlayingStore: Sendable {
    static let key = "nowPlaying"

    private let suiteName: String

    public init(suiteName: String = AppGroup.identifier) {
        self.suiteName = suiteName
    }

    /// Guarda el estado actual; `nil` lo borra y el widget muestra el estado vacío.
    public func save(_ state: NowPlayingAttributes.ContentState?) {
        // `UserDefaults` no es `Sendable`: se crea en cada llamada en lugar de guardarlo.
        guard let defaults = UserDefaults(suiteName: suiteName) else { return }
        guard let state, let data = try? JSONEncoder().encode(state) else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        defaults.set(data, forKey: Self.key)
    }

    /// Lo último que guardó la app, o `nil` si no hay nada o no se puede leer.
    public func load() -> NowPlayingAttributes.ContentState? {
        guard let data = UserDefaults(suiteName: suiteName)?.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(NowPlayingAttributes.ContentState.self, from: data)
    }
}
