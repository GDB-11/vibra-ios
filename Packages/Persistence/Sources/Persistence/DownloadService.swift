import Domain
import Foundation
import Observation
import SwiftData

/// Descargas para escuchar sin conexión (VIBR2-1225 y VIBR2-1226).
///
/// No decide quién puede descargar: pide permiso al backend y guarda hasta cuándo se lo dio.
/// El archivo no está cifrado y la caducidad se comprueba con el reloj del dispositivo: no es DRM.
@Observable
@MainActor
public final class DownloadService: DownloadsControlling {
    public nonisolated static let sessionIdentifier = "vibra.downloads"

    private var entries: [String: DownloadedTrack] = [:]
    private var states: [String: DownloadState] = [:]
    public private(set) var errorMessage: String?

    @ObservationIgnored private let access: any DownloadAccessRepository
    @ObservationIgnored private let catalog: any TrackListRepository
    @ObservationIgnored private let index: DownloadIndex
    @ObservationIgnored private let files: DownloadFileStore
    @ObservationIgnored private let transport: any DownloadTransport
    @ObservationIgnored private let now: @Sendable () -> Date
    /// Petición vigente por pista. Cancelar o borrar la invalida, aunque su respuesta llegue después.
    @ObservationIgnored private var requests: [String: UUID] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    /// Trabajo en curso. Es visible en el módulo para que las pruebas puedan esperarlo.
    @ObservationIgnored private(set) var workTasks: [String: Task<Void, Never>] = [:]

    public static func live(
        access: any DownloadAccessRepository,
        catalog: any TrackListRepository
    ) -> DownloadService {
        let persistent = try? ModelContainer(for: DownloadRecord.self)
        let fallback = ModelConfiguration(isStoredInMemoryOnly: true)
        guard let container = persistent ?? (try? ModelContainer(for: DownloadRecord.self, configurations: fallback))
        else { preconditionFailure("No se pudo crear el índice de descargas") }

        let files = DownloadFileStore.standard
        return DownloadService(
            access: access,
            catalog: catalog,
            index: DownloadIndex(modelContainer: container),
            files: files,
            transport: BackgroundDownloadTransport(identifier: sessionIdentifier, files: files)
        )
    }

    init(
        access: any DownloadAccessRepository,
        catalog: any TrackListRepository,
        index: DownloadIndex,
        files: DownloadFileStore,
        transport: any DownloadTransport,
        now: @escaping @Sendable () -> Date = { Date.now }
    ) {
        self.access = access
        self.catalog = catalog
        self.index = index
        self.files = files
        self.transport = transport
        self.now = now

        loadTask = Task { [weak self] in await self?.load() }
        eventTask = Task { [weak self, events = transport.events] in
            for await event in events {
                guard let self else { return }
                await self.handle(event)
            }
        }
    }

    public var tracks: [DownloadedTrack] {
        entries.values
            .filter { states[$0.id] != nil }
            .sorted { $0.track.title.localizedStandardCompare($1.track.title) == .orderedAscending }
    }

    public func state(for trackID: String) -> DownloadState? {
        guard let state = states[trackID] else { return nil }
        if state == .ready, let entry = entries[trackID], !entry.isAvailable(at: now()) {
            return .locked
        }
        return state
    }

    public func dismissError() {
        errorMessage = nil
    }

    public func download(trackID: String) {
        switch states[trackID] {
        case .downloading, .ready, .locked: return
        case .failed, nil: break
        }
        errorMessage = nil
        states[trackID] = .downloading(progress: 0)
        let request = UUID()
        requests[trackID] = request
        workTasks[trackID] = Task { [weak self] in
            await self?.begin(trackID: trackID, request: request, attempt: 0)
        }
    }

    public func remove(trackID: String) {
        requests[trackID] = nil
        states[trackID] = nil
        entries[trackID] = nil
        files.remove(trackID: trackID)
        workTasks[trackID] = Task { [transport, index] in
            await transport.cancel(trackID: trackID)
            try? await index.remove(trackID: trackID)
        }
    }

    public func removeAll() async {
        await loadTask?.value
        requests = [:]
        states = [:]
        entries = [:]
        errorMessage = nil
        files.removeAll()
        await transport.cancelAll()
        try? await index.removeAll()
    }

    public func handleBackgroundEvents() async {
        await transport.waitForBackgroundEvents()
    }

    public func localAudio(trackID: String) async -> LocalAudio {
        await loadTask?.value
        guard states[trackID] == .ready,
              let entry = entries[trackID],
              let file = files.existingFile(for: trackID)
        else { return .notDownloaded }
        if entry.isAvailable(at: now()) { return .available(file) }

        // El periodo terminó: solo se abre si el backend confirma que hay uno nuevo o una compra.
        guard case .granted(_, let availableUntil)? = try? await access.downloadAccess(trackID: trackID)
        else { return .locked }
        // Mientras se esperaba, la descarga pudo borrarse.
        guard let current = entries[trackID] else { return .notDownloaded }
        let renewed = DownloadedTrack(track: current.track, availableUntil: availableUntil)
        entries[trackID] = renewed
        try? await index.save(renewed)
        return renewed.isAvailable(at: now()) ? .available(file) : .locked
    }

    // MARK: - Privado

    private func load() async {
        let saved = (try? await index.all()) ?? []
        let active = await transport.activeTrackIDs()
        for download in saved {
            if files.existingFile(for: download.id) != nil {
                entries[download.id] = download
                states[download.id] = .ready
            } else if active.contains(download.id) {
                entries[download.id] = download
                states[download.id] = .downloading(progress: 0)
            } else {
                // Se interrumpió sin terminar.
                try? await index.remove(trackID: download.id)
            }
        }
    }

    private func begin(trackID: String, request: UUID, attempt: Int) async {
        await loadTask?.value
        do {
            let track: Track
            if let known = entries[trackID]?.track {
                track = known
            } else {
                track = try await catalog.track(id: trackID)
            }
            let grant = try await access.downloadAccess(trackID: trackID)
            guard requests[trackID] == request else { return }
            guard case .granted(let url, let availableUntil) = grant else {
                await fail(trackID, message: String(localized: "Necesitas una suscripción o comprar la canción para descargarla."))
                return
            }
            let download = DownloadedTrack(track: track, availableUntil: availableUntil)
            try await index.save(download)
            guard requests[trackID] == request else {
                try? await index.remove(trackID: trackID)
                return
            }
            entries[trackID] = download
            states[trackID] = .downloading(progress: 0)
            transport.start(url: url, trackID: trackID, attempt: attempt)
        } catch {
            guard requests[trackID] == request else { return }
            let message = (error as? ContentError) == .offline
                ? String(localized: "No se pudo descargar: no hay conexión con el servidor.")
                : String(localized: "No se pudo descargar la canción.")
            await fail(trackID, message: message)
        }
    }

    private func handle(_ event: DownloadEvent) async {
        await loadTask?.value
        switch event {
        case .progress(let trackID, let fraction):
            guard case .downloading = states[trackID] else { return }
            states[trackID] = .downloading(progress: fraction)
        case .finished(let trackID):
            guard entries[trackID] != nil else {
                // Terminó después de cancelarse o de cerrar sesión: no debe quedar el archivo.
                files.remove(trackID: trackID)
                return
            }
            requests[trackID] = nil
            states[trackID] = .ready
        case .failed(let trackID, let attempt, let urlRejected):
            guard entries[trackID] != nil, case .downloading = states[trackID] else { return }
            if urlRejected, attempt == 0 {
                // La URL firmada caducó antes de que el sistema ejecutara la tarea: se pide otra, una vez.
                let request = UUID()
                requests[trackID] = request
                await begin(trackID: trackID, request: request, attempt: 1)
            } else {
                await fail(trackID, message: String(localized: "No se pudo descargar la canción."))
            }
        }
    }

    private func fail(_ trackID: String, message: String) async {
        requests[trackID] = nil
        entries[trackID] = nil
        states[trackID] = .failed
        errorMessage = message
        try? await index.remove(trackID: trackID)
    }
}
