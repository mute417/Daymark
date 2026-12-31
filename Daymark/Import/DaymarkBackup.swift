import CoreTransferable
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// Portable local data only. CloudKit ownership and share permissions aren't transferable.
struct DaymarkBackup: Codable, Transferable {
    private let version: Int
    private let records: [Record]
    var count: Int { records.count }
    var containsPrivateEvents: Bool { records.contains { $0.isPrivate } }

    @MainActor
    init(events: [CountdownEvent]) {
        version = 2
        records = events.map { Record($0) }
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation<Self>(exportedContentType: .json) { backup in try backup.encoded() }
            .suggestedFileName("Daymark.json")
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(Self.self, from: data),
              (1...2).contains(backup.version), backup.records.allSatisfy(\.valid) else {
            throw ImportFailure.invalidBackup
        }
        return backup
    }

    @MainActor
    func restore(in context: ModelContext, excluding reservedIDs: Set<UUID> = []) throws -> Int {
        let current = try context.fetch(FetchDescriptor<CountdownEvent>(sortBy: [SortDescriptor(\.targetDate)]))
        var seen = reservedIDs.union(current.map(\.id))
        var hasBanner = current.contains { $0.isPinned && !$0.isMemory(at: .now) }
        let additions = records.filter { seen.insert($0.id).inserted }
        guard !additions.isEmpty else { return 0 }
        if context.hasChanges { try context.save() }
        do {
            try context.transaction {
                for record in additions {
                    let event = record.event()
                    event.isPinned = record.isPinned && !event.isMemory(at: .now) && !hasBanner
                    hasBanner = hasBanner || event.isPinned
                    context.insert(event)
                    for note in record.memories {
                        let entry = MemoryEntry(date: note.date, text: note.text)
                        entry.photoData = note.photoData
                        entry.videoData = note.videoData
                        entry.videoExtension = note.videoData == nil ? nil : MemoryMedia.fileExtension(note.videoExtension)
                        entry.videoPoster = note.videoPoster
                        context.insert(entry)
                        entry.event = event
                    }
                }
            }
        } catch {
            context.rollback()
            throw error
        }
        return additions.count
    }

    private struct Memory: Codable, Sendable {
        let date: Date
        let text: String
        let photoData, videoData, videoPoster: Data?
        let videoExtension: String?
    }

    private struct Record: Codable, Sendable {
        let id: UUID
        let title, shortLabel, notes: String
        let targetDate, createdAt: Date
        let archivedDate: Date?
        let recurrence, timeZoneID, calendarSystem: String
        let allDay: Bool
        let locationAddress: String?
        let photoZoom: Double?
        let location, backgroundMode, accentHex: String
        let latitude: Double?
        let longitude: Double?
        let photoData: Data?
        let photoFocalX, photoFocalY: Double
        let notificationsEnabled, timeSensitive: Bool
        let reminderMinuteOfDay: Int?
        let allowsCelebration: Bool?
        let reminderOffsets: [Int]
        let isPrivate, isArchived, isPinned: Bool
        let memories: [Memory]

        var valid: Bool {
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && ["once", "weekly", "monthly", "yearly"].contains(recurrence)
                && ["gregorian", "chinese", "islamic", "indian"].contains(calendarSystem)
                && ["auto", "color", "photo"].contains(backgroundMode)
                && (0...1).contains(photoFocalX) && (0...1).contains(photoFocalY)
                && (1...6).contains(photoZoom ?? 1)
                && (0..<1440).contains(reminderMinuteOfDay ?? 540)
                && ((latitude == nil && longitude == nil) || MapPoint(latitude: latitude, longitude: longitude) != nil)
                && Set(reminderOffsets).isSubset(of: [0, 1, 3, 7, 30])
        }

        @MainActor
        init(_ event: CountdownEvent) {
            id = event.id
            title = event.title
            shortLabel = event.shortLabel
            notes = event.notes
            targetDate = event.targetDate
            createdAt = event.createdAt
            archivedDate = event.archivedDate
            recurrence = event.recurrence
            timeZoneID = event.timeZoneID
            calendarSystem = event.calendarSystem
            allDay = event.allDay
            photoZoom = event.photoZoom
            locationAddress = event.locationAddress
            location = event.location
            latitude = event.latitude
            longitude = event.longitude
            backgroundMode = event.backgroundMode
            accentHex = event.accentHex
            photoData = event.photoData
            photoFocalX = event.photoFocalX
            photoFocalY = event.photoFocalY
            notificationsEnabled = event.notificationsEnabled
            reminderMinuteOfDay = event.reminderMinuteOfDay
            allowsCelebration = event.allowsCelebration
            timeSensitive = event.timeSensitive
            reminderOffsets = event.reminderOffsets
            isPrivate = event.isPrivate
            isArchived = event.isArchived
            isPinned = event.isPinned
            memories = event.memories.map {
                Memory(date: $0.date, text: $0.text, photoData: $0.photoData, videoData: $0.videoData,
                       videoPoster: $0.videoPoster, videoExtension: $0.videoExtension)
            }
        }

        @MainActor
        func event() -> CountdownEvent {
            let item = CountdownEvent(title: title, targetDate: targetDate)
            item.id = id
            item.shortLabel = shortLabel
            item.notes = notes
            item.createdAt = createdAt
            item.archivedDate = archivedDate
            item.recurrence = recurrence
            item.timeZoneID = timeZoneID
            item.calendarSystem = calendarSystem
            item.allDay = allDay
            item.photoZoom = photoZoom
            item.place = EventPlace(name: location, point: MapPoint(latitude: latitude, longitude: longitude), address: locationAddress)
            item.backgroundMode = backgroundMode
            item.accentHex = accentHex
            item.photoData = photoData
            item.photoFocalX = photoFocalX
            item.photoFocalY = photoFocalY
            item.notificationsEnabled = notificationsEnabled
            item.reminderMinuteOfDay = reminderMinuteOfDay
            item.allowsCelebration = allowsCelebration
            item.timeSensitive = timeSensitive
            item.reminderOffsets = Array(Set(reminderOffsets)).sorted()
            item.isPrivate = isPrivate
            item.isArchived = isArchived
            item.isShared = false
            return item
        }
    }
}
