import Foundation

/// Importe en centavos enteros con su código de moneda ISO 4217.
public struct Money: Hashable, Sendable {
    public let cents: Int
    public let currencyCode: String

    public init(cents: Int, currencyCode: String) {
        self.cents = cents
        self.currencyCode = currencyCode
    }

    /// Importe formateado según la configuración regional del dispositivo.
    public var formatted: String {
        (Decimal(cents) / 100).formatted(.currency(code: currencyCode))
    }
}

public struct Artist: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// Tono (0–359) del marcador que se ve sin imagen.
    public let artworkHue: Int
    /// Vacía si el artista no tiene imagen o la API no la configura.
    public let images: [CoverImage]

    public init(id: String, name: String, artworkHue: Int, images: [CoverImage] = []) {
        self.id = id
        self.name = name
        self.artworkHue = artworkHue
        self.images = images
    }

    /// Iniciales de las dos primeras palabras del nombre, para el marcador de posición.
    public var initials: String {
        name.split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
            .uppercased()
    }
}

/// Una versión de una portada o imagen de artista con su ancho en píxeles.
public struct CoverImage: Hashable, Sendable {
    public let width: Int
    public let url: URL

    public init(width: Int, url: URL) {
        self.width = width
        self.url = url
    }
}

public extension [CoverImage] {
    /// La portada más pequeña de al menos `minWidth` px o, si no la hay, la más grande.
    /// Una tarjeta de 140 pt en una pantalla 3x pide 420 px, así que conviene pedir más de lo que mide la vista.
    func url(minWidth: Int) -> URL? {
        let sorted = sorted { $0.width < $1.width }
        return (sorted.first { $0.width >= minWidth } ?? sorted.last)?.url
    }
}

public struct Album: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let artistID: String
    public let artistName: String
    public let year: Int
    public let trackCount: Int
    public let price: Money
    public let storeProductID: String?
    /// Respuesta del backend sobre los derechos del usuario. La app nunca la calcula.
    public let isLocked: Bool
    public let artworkHue: Int
    /// Vacía si el álbum no tiene portada o la API no la configura.
    public let covers: [CoverImage]

    public init(
        id: String,
        title: String,
        artistID: String,
        artistName: String,
        year: Int,
        trackCount: Int,
        price: Money,
        storeProductID: String?,
        isLocked: Bool,
        artworkHue: Int,
        covers: [CoverImage] = []
    ) {
        self.id = id
        self.title = title
        self.artistID = artistID
        self.artistName = artistName
        self.year = year
        self.trackCount = trackCount
        self.price = price
        self.storeProductID = storeProductID
        self.isLocked = isLocked
        self.artworkHue = artworkHue
        self.covers = covers
    }
}

public struct Track: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let albumID: String
    public let albumTitle: String
    public let artistName: String
    public let number: Int
    public let durationSeconds: Int
    public let price: Money
    public let storeProductID: String?
    /// Respuesta del backend sobre los derechos del usuario. La app nunca la calcula.
    public let isLocked: Bool
    public let artworkHue: Int
    /// Portada publicada por el backend; sin ella se dibuja la provisional.
    public let coverURL: URL?

    public init(
        id: String,
        title: String,
        albumID: String,
        albumTitle: String,
        artistName: String,
        number: Int,
        durationSeconds: Int,
        price: Money,
        storeProductID: String?,
        isLocked: Bool,
        artworkHue: Int,
        coverURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.albumID = albumID
        self.albumTitle = albumTitle
        self.artistName = artistName
        self.number = number
        self.durationSeconds = durationSeconds
        self.price = price
        self.storeProductID = storeProductID
        self.isLocked = isLocked
        self.artworkHue = artworkHue
        self.coverURL = coverURL
    }
}

public struct Playlist: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let trackCount: Int
    public let artworkHue: Int

    public init(id: String, name: String, trackCount: Int, artworkHue: Int) {
        self.id = id
        self.name = name
        self.trackCount = trackCount
        self.artworkHue = artworkHue
    }
}

/// Una canción dentro de una lista. Una pista puede repetirse, así que cada entrada tiene su propio ID.
public struct PlaylistEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let track: Track

    public init(id: String, track: Track) {
        self.id = id
        self.track = track
    }
}

/// Una reproducción registrada en el historial.
public struct PlayEvent: Identifiable, Hashable, Sendable {
    public let id: String
    public let track: Track
    public let playedAt: Date

    public init(id: String, track: Track, playedAt: Date) {
        self.id = id
        self.track = track
        self.playedAt = playedAt
    }
}

/// Resultados de una búsqueda, agrupados por tipo.
public struct SearchResults: Hashable, Sendable {
    public let artists: [Artist]
    public let albums: [Album]
    public let tracks: [Track]

    public init(artists: [Artist] = [], albums: [Album] = [], tracks: [Track] = []) {
        self.artists = artists
        self.albums = albums
        self.tracks = tracks
    }

    public var isEmpty: Bool {
        artists.isEmpty && albums.isEmpty && tracks.isEmpty
    }
}

/// Página de resultados con paginación por cursor.
public struct Page<Item: Sendable>: Sendable {
    public let items: [Item]
    /// `nil` cuando no hay más páginas.
    public let nextCursor: String?

    public init(items: [Item], nextCursor: String? = nil) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

extension Int {
    /// Segundos en formato `m:ss`.
    public var formattedAsTrackTime: String {
        Duration.seconds(self).formatted(.time(pattern: .minuteSecond))
    }
}
