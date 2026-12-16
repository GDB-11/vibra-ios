import Domain
import Foundation
import SwiftData

/// Metadatos de una descarga. La URL firmada nunca se guarda.
@Model
final class DownloadRecord {
    @Attribute(.unique) var trackID: String
    var title: String
    var albumID: String
    var albumTitle: String
    var artistName: String
    var number: Int
    var durationSeconds: Int
    var priceCents: Int
    var currencyCode: String
    var storeProductID: String?
    var artworkHue: Int
    var coverURL: URL?
    var availableUntil: Date?

    init(track: Track, availableUntil: Date?) {
        trackID = track.id
        title = track.title
        albumID = track.albumID
        albumTitle = track.albumTitle
        artistName = track.artistName
        number = track.number
        durationSeconds = track.durationSeconds
        priceCents = track.price.cents
        currencyCode = track.price.currencyCode
        storeProductID = track.storeProductID
        artworkHue = track.artworkHue
        coverURL = track.coverURL
        self.availableUntil = availableUntil
    }

    var downloadedTrack: DownloadedTrack {
        DownloadedTrack(
            track: Track(
                id: trackID,
                title: title,
                albumID: albumID,
                albumTitle: albumTitle,
                artistName: artistName,
                number: number,
                durationSeconds: durationSeconds,
                price: Money(cents: priceCents, currencyCode: currencyCode),
                storeProductID: storeProductID,
                // Solo se descarga con derecho; la caducidad se lleva aparte.
                isLocked: false,
                artworkHue: artworkHue,
                coverURL: coverURL
            ),
            availableUntil: availableUntil
        )
    }
}

/// Índice de descargas sobre SwiftData.
@ModelActor
actor DownloadIndex {
    func all() throws -> [DownloadedTrack] {
        try modelContext.fetch(FetchDescriptor<DownloadRecord>()).map(\.downloadedTrack)
    }

    func save(_ download: DownloadedTrack) throws {
        if let existing = try record(for: download.id) {
            existing.availableUntil = download.availableUntil
        } else {
            modelContext.insert(DownloadRecord(track: download.track, availableUntil: download.availableUntil))
        }
        try modelContext.save()
    }

    func remove(trackID: String) throws {
        guard let existing = try record(for: trackID) else { return }
        modelContext.delete(existing)
        try modelContext.save()
    }

    func removeAll() throws {
        for existing in try modelContext.fetch(FetchDescriptor<DownloadRecord>()) {
            modelContext.delete(existing)
        }
        try modelContext.save()
    }

    private func record(for trackID: String) throws -> DownloadRecord? {
        var descriptor = FetchDescriptor<DownloadRecord>(predicate: #Predicate { $0.trackID == trackID })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
