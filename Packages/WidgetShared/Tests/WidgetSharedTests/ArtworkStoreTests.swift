import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import WidgetShared

struct ArtworkStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "ArtworkStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    private var store: ArtworkStore { ArtworkStore(directory: directory) }

    private func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func savedArtworkIsShrunkToAThumbnail() throws {
        defer { cleanUp() }
        #expect(store.save(imageData: try pngData(width: 1000, height: 800), for: "album-1"))

        let url = try #require(store.fileURL(for: "album-1"))
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(image.width, image.height) == ArtworkStore.maxPixelSize)
    }

    @Test func savingANewArtworkRemovesThePreviousOne() throws {
        defer { cleanUp() }
        store.save(imageData: try pngData(width: 50, height: 50), for: "album-1")

        store.save(imageData: try pngData(width: 50, height: 50), for: "album-2")

        #expect(store.fileURL(for: "album-1") == nil)
        #expect(store.fileURL(for: "album-2") != nil)
    }

    @Test func savingAgainReplacesTheFile() throws {
        defer { cleanUp() }
        store.save(imageData: try pngData(width: 50, height: 50), for: "album-1")

        #expect(store.save(imageData: try pngData(width: 60, height: 60), for: "album-1"))
        #expect(store.fileURL(for: "album-1") != nil)
    }

    @Test func dataThatIsNotAnImageIsRejected() {
        defer { cleanUp() }
        #expect(!store.save(imageData: Data("no es una imagen".utf8), for: "album-1"))
        #expect(store.fileURL(for: "album-1") == nil)
    }

    @Test func missingArtworkHasNoFile() {
        #expect(store.fileURL(for: "album-1") == nil)
    }

    @Test func keysCannotLeaveTheFolder() throws {
        defer { cleanUp() }
        store.save(imageData: try pngData(width: 50, height: 50), for: "../../fuera")

        let url = try #require(store.fileURL(for: "../../fuera"))
        #expect(url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)
    }

    private func pngData(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
