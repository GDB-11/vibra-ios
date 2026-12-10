import Domain
import Foundation
import WidgetShared

/// Descarga la portada de lo que suena y deja una miniatura en el App Group,
/// porque el widget y la Live Activity no pueden descargar imágenes.
enum ArtworkController {
    /// La clave de la miniatura ya guardada, o `nil` si la pista no tiene portada o no se pudo descargar.
    static func prepare(for track: Track) async -> String? {
        guard let url = track.coverURL else { return nil }
        return await download(url, key: track.albumID)
    }

    // Las portadas son de álbum: todas las pistas de un álbum comparten la misma miniatura.
    // `@concurrent` saca la descarga y la reducción de la imagen del actor principal.
    @concurrent
    private static func download(_ url: URL, key: String) async -> String? {
        let store = ArtworkStore()
        if store.fileURL(for: key) != nil { return key }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              // Guardar borra las demás miniaturas: una descarga ya cancelada no debe borrar la del álbum nuevo.
              !Task.isCancelled,
              store.save(imageData: data, for: key)
        else { return nil }
        return key
    }
}
