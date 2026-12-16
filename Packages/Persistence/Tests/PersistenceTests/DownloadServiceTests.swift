import Domain
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import Persistence

private final class FakeAccess: DownloadAccessRepository {
    private let result: Mutex<Result<DownloadGrant, ContentError>>
    private let calls = Mutex(0)

    init(_ result: Result<DownloadGrant, ContentError>) {
        self.result = Mutex(result)
    }

    var callCount: Int { calls.withLock { $0 } }

    func set(_ newResult: Result<DownloadGrant, ContentError>) {
        result.withLock { $0 = newResult }
    }

    func downloadAccess(trackID: String) async throws -> DownloadGrant {
        calls.withLock { $0 += 1 }
        return try result.withLock { $0 }.get()
    }
}

private struct FakeCatalog: TrackListRepository {
    let value: Track

    func tracks(cursor: String?) async throws -> Page<Track> { Page(items: [value]) }
    func track(id: String) async throws -> Track { value }
}

private final class FakeTransport: DownloadTransport {
    let events: AsyncStream<DownloadEvent>
    let continuation: AsyncStream<DownloadEvent>.Continuation
    private let attempts = Mutex<[Int]>([])

    init() {
        (events, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
    }

    var startedAttempts: [Int] { attempts.withLock { $0 } }

    func start(url: URL, trackID: String, attempt: Int) {
        attempts.withLock { $0.append(attempt) }
    }

    func activeTrackIDs() async -> Set<String> { [] }
    func cancel(trackID: String) async {}
    func cancelAll() async {}
    func waitForBackgroundEvents() async {}
}

private final class Clock: Sendable {
    private let date = Mutex(Date(timeIntervalSince1970: 1_000_000))

    var now: Date { date.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { date.withLock { $0 += seconds } }
}

@MainActor
struct DownloadServiceTests {
    private let trackID = "11111111-1111-4111-8111-111111111111"
    private let url = URL(fileURLWithPath: "/firmada.flac")
    private let clock = Clock()
    private let transport = FakeTransport()
    private let files = DownloadFileStore(
        directory: URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    )
    private let index: DownloadIndex

    init() throws {
        let container = try ModelContainer(
            for: DownloadRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        index = DownloadIndex(modelContainer: container)
    }

    private var track: Track {
        Track(
            id: trackID, title: "Pista", albumID: "a", albumTitle: "Álbum", artistName: "Banda",
            number: 1, durationSeconds: 200, price: Money(cents: 340, currencyCode: "PEN"),
            storeProductID: nil, isLocked: false, artworkHue: 0
        )
    }

    private func makeService(_ access: FakeAccess) -> DownloadService {
        let clock = self.clock
        return DownloadService(
            access: access,
            catalog: FakeCatalog(value: track),
            index: index,
            files: files,
            transport: transport,
            now: { clock.now }
        )
    }

    private func installFile() throws {
        let source = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("audio".utf8).write(to: source)
        try files.install(source, for: trackID)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<500 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }

    /// Descarga completa: permiso, tarea y archivo en su sitio.
    private func downloaded(_ access: FakeAccess) async throws -> DownloadService {
        let service = makeService(access)
        service.download(trackID: trackID)
        await service.workTasks[trackID]?.value
        try installFile()
        transport.continuation.yield(.finished(trackID: trackID))
        await waitUntil { service.state(for: trackID) != .downloading(progress: 0) }
        return service
    }

    @Test func unaDescargaCompradaSuenaSinConsultar() async throws {
        let access = FakeAccess(.success(.granted(url: url, availableUntil: nil)))
        let service = try await downloaded(access)
        access.set(.failure(.offline))
        clock.advance(10_000_000)

        #expect(await service.localAudio(trackID: trackID) == .available(try files.fileURL(for: trackID)))
        #expect(access.callCount == 1)
    }

    @Test func sinDescargaNoHayAudioLocal() async {
        let service = makeService(FakeAccess(.failure(.offline)))

        #expect(await service.localAudio(trackID: trackID) == .notDownloaded)
    }

    @Test func alTerminarElPeriodoSinRedQuedaBloqueada() async throws {
        let access = FakeAccess(.success(.granted(url: url, availableUntil: clock.now + 60)))
        let service = try await downloaded(access)
        access.set(.failure(.offline))
        clock.advance(60)

        #expect(service.state(for: trackID) == .locked)
        #expect(await service.localAudio(trackID: trackID) == .locked)
        #expect(files.existingFile(for: trackID) != nil)
    }

    @Test func alTerminarElPeriodoSinRenovarQuedaBloqueada() async throws {
        let access = FakeAccess(.success(.granted(url: url, availableUntil: clock.now + 60)))
        let service = try await downloaded(access)
        access.set(.success(.locked))
        clock.advance(61)

        #expect(await service.localAudio(trackID: trackID) == .locked)
        #expect(files.existingFile(for: trackID) != nil)
    }

    @Test func unaRenovacionLaDesbloqueaSinVolverADescargar() async throws {
        let access = FakeAccess(.success(.granted(url: url, availableUntil: clock.now + 60)))
        let service = try await downloaded(access)
        clock.advance(61)
        access.set(.success(.granted(url: url, availableUntil: clock.now + 600)))

        #expect(await service.localAudio(trackID: trackID) == .available(try files.fileURL(for: trackID)))
        #expect(service.state(for: trackID) == .ready)
        #expect(transport.startedAttempts == [0])
    }

    @Test func sinDerechoNoSeInicia() async {
        let service = makeService(FakeAccess(.success(.locked)))

        service.download(trackID: trackID)
        await service.workTasks[trackID]?.value

        #expect(service.state(for: trackID) == .failed)
        #expect(service.errorMessage != nil)
        #expect(transport.startedAttempts.isEmpty)
    }

    @Test func unaURLRechazadaSeReintentaUnaSolaVez() async {
        let service = makeService(FakeAccess(.success(.granted(url: url, availableUntil: nil))))
        service.download(trackID: trackID)
        await service.workTasks[trackID]?.value

        transport.continuation.yield(.failed(trackID: trackID, attempt: 0, urlRejected: true))
        await waitUntil { transport.startedAttempts == [0, 1] }

        transport.continuation.yield(.failed(trackID: trackID, attempt: 1, urlRejected: true))
        await waitUntil { service.state(for: trackID) == .failed }
        #expect(transport.startedAttempts == [0, 1])
    }

    @Test func elProgresoSePublica() async {
        let service = makeService(FakeAccess(.success(.granted(url: url, availableUntil: nil))))
        service.download(trackID: trackID)
        await service.workTasks[trackID]?.value

        transport.continuation.yield(.progress(trackID: trackID, fraction: 0.5))

        await waitUntil { service.state(for: trackID) == .downloading(progress: 0.5) }
    }

    @Test func alRelanzarSeRecuperaLoDescargado() async throws {
        try await index.save(DownloadedTrack(track: track, availableUntil: nil))
        try installFile()

        let service = makeService(FakeAccess(.failure(.offline)))

        #expect(await service.localAudio(trackID: trackID) == .available(try files.fileURL(for: trackID)))
        #expect(service.tracks.map(\.id) == [trackID])
    }

    @Test func borrarTodoQuitaArchivosEIndice() async throws {
        let service = try await downloaded(FakeAccess(.success(.granted(url: url, availableUntil: nil))))

        await service.removeAll()

        #expect(files.existingFile(for: trackID) == nil)
        #expect(try await index.all().isEmpty)
        #expect(service.tracks.isEmpty)
    }

    @Test func unArchivoQueTerminaDespuesDeCancelarSeBorra() async throws {
        let service = makeService(FakeAccess(.success(.granted(url: url, availableUntil: nil))))
        service.download(trackID: trackID)
        await service.workTasks[trackID]?.value

        service.remove(trackID: trackID)
        try installFile()
        transport.continuation.yield(.finished(trackID: trackID))

        await waitUntil { files.existingFile(for: trackID) == nil }
    }

    @Test func unIDQueNoEsUUIDNoFormaUnaRuta() {
        #expect(throws: (any Error).self) { _ = try files.fileURL(for: "../fuera") }
    }
}
