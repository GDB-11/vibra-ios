import Foundation

enum DownloadEvent: Sendable, Equatable {
    case progress(trackID: String, fraction: Double)
    /// El archivo ya está en su sitio.
    case finished(trackID: String)
    case failed(trackID: String, attempt: Int, urlRejected: Bool)
}

/// Transferencia de los archivos. Permite sustituir `URLSession` en las pruebas.
protocol DownloadTransport: Sendable {
    var events: AsyncStream<DownloadEvent> { get }

    func start(url: URL, trackID: String, attempt: Int)
    func activeTrackIDs() async -> Set<String>
    func cancel(trackID: String) async
    func cancelAll() async
    func waitForBackgroundEvents() async
}
