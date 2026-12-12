import Domain
import Foundation
import Testing

@testable import Playback

@MainActor
struct PlaybackCommandsTests {
    private let engine = FakeAudioEngine()
    private let fullURL = URL(fileURLWithPath: "/pista.flac")
    private let previewURL = URL(fileURLWithPath: "/previa.m4a")

    private func makeService(_ streaming: any StreamingRepository) -> PlaybackService {
        PlaybackService(
            streaming: streaming,
            engine: engine,
            session: FakeAudioSession(),
            publisher: FakeNowPlayingPublisher(),
            remoteCommands: FakeRemoteCommands()
        )
    }

    @Test func conAccesoSuenaLaPista() async throws {
        let service = makeService(FakeStreaming(access: .granted(url: fullURL)))
        let track = try #require(SampleData.tracks.first)

        let outcome = await PlaybackCommands(playback: service).play(track)

        #expect(outcome == .playing(track))
        #expect(engine.loadedURLs == [fullURL])
    }

    @Test func sinAccesoSuenaLaVistaPreviaSinDejarElBloqueo() async throws {
        let service = makeService(FakeStreaming(access: .locked(previewURL: previewURL)))
        let track = try #require(SampleData.tracks.first)

        let outcome = await PlaybackCommands(playback: service).play(track)

        #expect(outcome == .preview(track))
        #expect(engine.loadedURLs == [previewURL])
        #expect(service.issue == nil)
    }

    @Test func sinAccesoNiVistaPreviaNoSuenaNada() async throws {
        let service = makeService(FakeStreaming(access: .locked(previewURL: nil)))
        let track = try #require(SampleData.tracks.first)

        let outcome = await PlaybackCommands(playback: service).play(track)

        #expect(outcome == .locked(track))
        #expect(engine.loadedURLs.isEmpty)
        #expect(service.issue == nil)
    }

    @Test func unFalloSeDevuelveYSeConservaElAviso() async throws {
        let service = makeService(FakeStreaming(access: nil, error: .offline))
        let track = try #require(SampleData.tracks.first)

        let outcome = await PlaybackCommands(playback: service).play(track)

        #expect(outcome == .failed(.offline))
        #expect(service.issue == .failed(track: track, reason: .offline))
    }

    @Test func pausaYReanudaLaPistaAbierta() async throws {
        let service = makeService(FakeStreaming(access: .granted(url: fullURL)))
        let commands = PlaybackCommands(playback: service)
        let track = try #require(SampleData.tracks.first)
        _ = await commands.play(track)

        #expect(commands.pause() == .paused)
        #expect(commands.pause() == .paused)
        #expect(!engine.isPlaying)

        #expect(await commands.resume() == .playing(track))
        #expect(engine.isPlaying)
    }

    @Test func sinPistaAbiertaNoHayNadaQueReanudarNiPausar() async {
        let commands = PlaybackCommands(playback: makeService(FakeStreaming(access: nil)))

        #expect(await commands.resume() == .nothingToPlay)
        #expect(commands.pause() == .nothingToPlay)
    }
}
