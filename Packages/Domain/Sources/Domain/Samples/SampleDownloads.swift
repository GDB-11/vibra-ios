import Foundation
import Observation

/// Descargas en memoria, para las vistas previas y las pruebas.
@Observable
@MainActor
public final class SampleDownloads: DownloadsControlling {
    public private(set) var tracks: [DownloadedTrack]
    public private(set) var errorMessage: String?

    public init(tracks: [DownloadedTrack] = []) {
        self.tracks = tracks
    }

    public func state(for trackID: String) -> DownloadState? {
        tracks.contains { $0.id == trackID } ? .ready : nil
    }

    public func download(trackID: String) {}

    public func remove(trackID: String) {
        tracks.removeAll { $0.id == trackID }
    }

    public func dismissError() {
        errorMessage = nil
    }

    public func removeAll() async {
        tracks = []
    }

    public func handleBackgroundEvents() async {}

    public func localAudio(trackID: String) async -> LocalAudio {
        .notDownloaded
    }
}
