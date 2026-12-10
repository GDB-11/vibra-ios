import ActivityKit
import Foundation

/// Datos de la Live Activity "Reproduciendo ahora".
public struct NowPlayingAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public let title: String
        public let artistName: String
        public let albumTitle: String
        public let artworkHue: Int
        /// Avance entre 0 y 1.
        public let progress: Double
        public let isPlaying: Bool
        /// Clave de la miniatura en `ArtworkStore`; `nil` mientras no esté descargada o si no hay portada.
        public let artworkKey: String?

        public init(
            title: String,
            artistName: String,
            albumTitle: String,
            artworkHue: Int,
            progress: Double,
            isPlaying: Bool,
            artworkKey: String? = nil
        ) {
            self.title = title
            self.artistName = artistName
            self.albumTitle = albumTitle
            self.artworkHue = artworkHue
            self.progress = progress
            self.isPlaying = isPlaying
            self.artworkKey = artworkKey
        }

        public var subtitle: String { "\(artistName) — \(albumTitle)" }
    }

    public init() {}
}

/// Contenido de ejemplo para el marcador de posición, la galería de widgets y las vistas previas.
public enum NowPlayingSample {
    public static let trackID = "itit-2"

    public static let state = NowPlayingAttributes.ContentState(
        title: "Last Nite",
        artistName: "The Strokes",
        albumTitle: "Is This It",
        artworkHue: 205,
        progress: 0.34,
        isPlaying: true
    )
}

/// Enlace con el que el widget y la Live Activity abren el reproductor.
public enum VibraDeepLink {
    public static let scheme = "vibra"
    public static let playerHost = "player"
    public static let player = URL(string: "\(scheme)://\(playerHost)")
}
