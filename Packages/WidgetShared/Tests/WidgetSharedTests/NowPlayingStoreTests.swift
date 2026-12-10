import Foundation
import Testing
@testable import WidgetShared

struct NowPlayingStoreTests {
    private let suiteName = "NowPlayingStoreTests.\(UUID().uuidString)"

    private var store: NowPlayingStore { NowPlayingStore(suiteName: suiteName) }

    private func cleanUp() {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    @Test func savedStateIsLoadedBack() throws {
        defer { cleanUp() }
        store.save(NowPlayingSample.state)

        let loaded = try #require(store.load())
        #expect(loaded == NowPlayingSample.state)
    }

    @Test func savingNilClearsTheState() {
        defer { cleanUp() }
        store.save(NowPlayingSample.state)

        store.save(nil)

        #expect(store.load() == nil)
    }

    @Test func stateSavedBeforeArtworkStillLoads() throws {
        defer { cleanUp() }
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let json = """
        {"title":"Last Nite","artistName":"The Strokes","albumTitle":"Is This It",\
        "artworkHue":205,"progress":0.34,"isPlaying":true}
        """
        defaults.set(Data(json.utf8), forKey: NowPlayingStore.key)

        let loaded = try #require(store.load())
        #expect(loaded.title == "Last Nite")
        #expect(loaded.artworkKey == nil)
    }

    @Test func emptyStoreLoadsNil() {
        defer { cleanUp() }
        #expect(store.load() == nil)
    }

    @Test func unreadableDataLoadsNil() throws {
        defer { cleanUp() }
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.set(Data("no es json".utf8), forKey: NowPlayingStore.key)

        #expect(store.load() == nil)
    }
}
