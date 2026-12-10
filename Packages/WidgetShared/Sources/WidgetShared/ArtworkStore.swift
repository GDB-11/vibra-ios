import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Miniatura de la portada de lo que suena, guardada en el App Group.
/// Las extensiones no pueden descargar imágenes, así que la app la descarga y la deja aquí.
public struct ArtworkStore: Sendable {
    /// Lado mayor de la miniatura, en píxeles: basta para la portada más grande del widget (60 pt a 3x).
    public static let maxPixelSize = 180

    private let directory: URL?

    /// Usa la carpeta `Artwork` del App Group; `nil` si el App Group no está activo.
    public init() {
        directory = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)?
            .appending(path: "Artwork", directoryHint: .isDirectory)
    }

    /// Para pruebas: guarda en la carpeta indicada.
    public init(directory: URL) {
        self.directory = directory
    }

    /// La miniatura guardada para esa clave, si existe.
    public func fileURL(for key: String) -> URL? {
        guard let url = location(for: key), FileManager.default.fileExists(atPath: url.path()) else { return nil }
        return url
    }

    /// Reduce la imagen a miniatura y la guarda con esa clave. Borra las demás, porque solo hace falta
    /// la de lo que suena. Devuelve `false` si los datos no son una imagen o no se pudo escribir.
    @discardableResult
    public func save(imageData: Data, for key: String) -> Bool {
        guard let directory, let url = location(for: key), let thumbnail = Self.thumbnail(from: imageData) else {
            return false
        }
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            // Se escribe aparte y luego se mueve, para que el widget nunca lea un archivo a medias.
            let temporary = directory.appending(path: "\(UUID().uuidString).tmp")
            guard Self.writeJPEG(thumbnail, to: temporary) else { return false }
            if fileManager.fileExists(atPath: url.path()) {
                _ = try fileManager.replaceItemAt(url, withItemAt: temporary)
            } else {
                try fileManager.moveItem(at: temporary, to: url)
            }
            removeAll(except: url)
            return true
        } catch {
            return false
        }
    }

    private func location(for key: String) -> URL? {
        // Las claves vienen de la API (UUID); se filtran para que nunca salgan de la carpeta.
        let safe = String(key.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" })
        guard let directory, !safe.isEmpty else { return nil }
        return directory.appending(path: "\(safe).jpg")
    }

    private func removeAll(except kept: URL) {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for file in files where file.lastPathComponent != kept.lastPathComponent {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func thumbnail(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func writeJPEG(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return false }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }
}
