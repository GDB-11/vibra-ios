import Observation

/// Reproductor simulado: recuerda qué pista se abrió, sin audio y con un avance fijo.
@Observable
@MainActor
public final class SamplePlaybackController: PlaybackControlling {
    public private(set) var nowPlaying: NowPlaying?
    public private(set) var issue: PlaybackIssue?
    public var canSeek: Bool
    public private(set) var hasQueue: Bool

    public init(nowPlaying: NowPlaying? = nil, issue: PlaybackIssue? = nil, canSeek: Bool = true, hasQueue: Bool = false) {
        self.hasQueue = hasQueue
        self.canSeek = canSeek
        self.nowPlaying = nowPlaying
        self.issue = issue
    }

    public func play(_ track: Track, isPreview: Bool) {
        issue = nil
        hasQueue = false
        nowPlaying = Self.sample(track, isPreview: isPreview)
    }

    public func play(queue tracks: [Track]) {
        guard let first = tracks.first else { return }
        play(first, isPreview: false)
        hasQueue = tracks.count > 1
    }

    public func togglePlayPause() {}
    public func skipToNext() {}
    public func skipToPrevious() {}
    public func waitUntilLoaded() async {}

    public func seek(to seconds: Double) {
        guard canSeek, let current = nowPlaying, seconds.isFinite else { return }
        nowPlaying = NowPlaying(
            track: current.track,
            elapsedSeconds: Int(min(max(seconds, 0), Double(current.durationSeconds))),
            durationSeconds: current.durationSeconds,
            isPlaying: current.isPlaying,
            isPreview: current.isPreview
        )
    }

    public func stop() {
        issue = nil
        nowPlaying = nil
        hasQueue = false
    }

    public func clearIssue() {
        issue = nil
    }

    public static func sample(_ track: Track, isPreview: Bool = false) -> NowPlaying {
        NowPlaying(
            track: track,
            elapsedSeconds: isPreview ? 8 : 61,
            durationSeconds: isPreview ? 30 : track.durationSeconds,
            isPlaying: true,
            isPreview: isPreview
        )
    }
}
