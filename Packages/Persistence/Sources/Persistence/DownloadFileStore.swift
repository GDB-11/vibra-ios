import Foundation

/// Archivos de audio descargados, uno por pista: `{trackID}.flac`.
struct DownloadFileStore: Sendable {
    struct InvalidTrackID: Error {}

    let directory: URL

    static var standard: DownloadFileStore {
        DownloadFileStore(
            directory: URL.applicationSupportDirectory.appending(path: "DownloadedAudio", directoryHint: .isDirectory)
        )
    }

    /// El ID forma parte de la ruta, así que solo se admite un UUID.
    func fileURL(for trackID: String) throws -> URL {
        guard UUID(uuidString: trackID) != nil else { throw InvalidTrackID() }
        return directory.appending(path: "\(trackID).flac", directoryHint: .notDirectory)
    }

    func existingFile(for trackID: String) -> URL? {
        guard let url = try? fileURL(for: trackID),
              FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        else { return nil }
        return url
    }

    func install(_ source: URL, for trackID: String) throws {
        let destination = try fileURL(for: trackID)
        try prepareDirectory()
        if existingFile(for: trackID) != nil {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: source, to: destination)
    }

    func remove(trackID: String) {
        guard let url = existingFile(for: trackID) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Se pueden volver a descargar: no van a la copia de iCloud.
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
