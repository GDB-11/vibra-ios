import Foundation
import Synchronization

/// `URLSession` en segundo plano: el sistema sigue descargando con la app suspendida (VIBR2-1225).
///
/// Nunca registra URLs firmadas ni errores que puedan incluirlas.
final class BackgroundDownloadTransport: DownloadTransport {
    let events: AsyncStream<DownloadEvent>

    private let session: URLSession
    private let delegate: BackgroundDownloadDelegate

    init(identifier: String, files: DownloadFileStore) {
        let (events, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
        let delegate = BackgroundDownloadDelegate(files: files, continuation: continuation)
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        self.events = events
        self.delegate = delegate
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    func start(url: URL, trackID: String, attempt: Int) {
        let task = session.downloadTask(with: url)
        task.taskDescription = DownloadTaskTag(trackID: trackID, attempt: attempt).description
        task.resume()
    }

    func activeTrackIDs() async -> Set<String> {
        let tasks = await session.allTasks
        return Set(tasks.compactMap { DownloadTaskTag($0.taskDescription)?.trackID })
    }

    func cancel(trackID: String) async {
        for task in await session.allTasks where DownloadTaskTag(task.taskDescription)?.trackID == trackID {
            task.cancel()
        }
    }

    func cancelAll() async {
        for task in await session.allTasks {
            task.cancel()
        }
    }

    func waitForBackgroundEvents() async {
        // Con límite: el sistema da poco tiempo de ejecución en segundo plano.
        for _ in 0..<100 {
            if delegate.consumeDidFinishEvents() { return }
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        }
    }
}

/// Lo que identifica a una tarea. Va en `taskDescription`, que sobrevive a un reinicio de la app.
struct DownloadTaskTag: Equatable, CustomStringConvertible {
    let trackID: String
    let attempt: Int

    init(trackID: String, attempt: Int) {
        self.trackID = trackID
        self.attempt = attempt
    }

    init?(_ description: String?) {
        guard let parts = description?.split(separator: "|"), parts.count == 2,
              let attempt = Int(parts[1])
        else { return nil }
        trackID = String(parts[0])
        self.attempt = attempt
    }

    var description: String { "\(trackID)|\(attempt)" }
}

final class BackgroundDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let files: DownloadFileStore
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let didFinishEvents = Mutex(false)

    init(files: DownloadFileStore, continuation: AsyncStream<DownloadEvent>.Continuation) {
        self.files = files
        self.continuation = continuation
    }

    func consumeDidFinishEvents() -> Bool {
        didFinishEvents.withLock { finished in
            defer { finished = false }
            return finished
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let tag = DownloadTaskTag(downloadTask.taskDescription), totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        continuation.yield(.progress(trackID: tag.trackID, fraction: min(max(fraction, 0), 1)))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let tag = DownloadTaskTag(downloadTask.taskDescription) else { return }
        // Una respuesta de error también "termina": su cuerpo no es audio.
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode
        guard status == 200 else {
            continuation.yield(.failed(trackID: tag.trackID, attempt: tag.attempt, urlRejected: status == 403))
            return
        }
        do {
            // Antes de volver: el sistema borra `location` al terminar este método.
            try files.install(location, for: tag.trackID)
            continuation.yield(.finished(trackID: tag.trackID))
        } catch {
            continuation.yield(.failed(trackID: tag.trackID, attempt: tag.attempt, urlRejected: false))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let tag = DownloadTaskTag(task.taskDescription) else { return }
        // Una cancelación la pidió la app, que ya actualizó su estado.
        if (error as? URLError)?.code == .cancelled { return }
        continuation.yield(.failed(trackID: tag.trackID, attempt: tag.attempt, urlRejected: false))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        didFinishEvents.withLock { $0 = true }
    }
}
