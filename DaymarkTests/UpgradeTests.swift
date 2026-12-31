import Foundation
import SwiftData
import XCTest
@testable import Daymark

final class UpgradeTests: XCTestCase {
    @MainActor
    func testOpeningAnExistingStorePreservesProtectedEventsAndMemories() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Daymark.store")
        let id = try autoreleasepool { () throws -> UUID in
            let schema = Schema([PreviousVersion.CountdownEvent.self, PreviousVersion.MemoryEntry.self])
            let config = ModelConfiguration("Daymark", schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            let event = PreviousVersion.CountdownEvent(title: "Existing trip", targetDate: .now)
            event.isPrivate = true
            event.businessDaysOnly = true
            event.photoData = Data([2, 4, 6])
            event.location = "Oak Road"
            event.reminderOffsets = [0, 7]
            context.insert(event)
            let entry = PreviousVersion.MemoryEntry(date: .now, text: "Booked")
            context.insert(entry)
            entry.event = event
            try context.save()
            return event.id
        }

        let schema = Schema([CountdownEvent.self, MemoryEntry.self])
        let config = ModelConfiguration("Daymark", schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let all = try context.fetch(FetchDescriptor<CountdownEvent>())
        XCTAssertEqual(all.count, 1)
        let event = try XCTUnwrap(all.first)
        XCTAssertEqual(event.id, id)
        XCTAssertEqual(event.title, "Existing trip")
        XCTAssertTrue(event.isPrivate)
        XCTAssertNil(event.place.point)
        XCTAssertEqual(event.location, "Oak Road")
        XCTAssertEqual(event.photoData, Data([2, 4, 6]))
        XCTAssertEqual(event.reminderOffsets, [0, 7])
        XCTAssertEqual(event.memories.first?.text, "Booked")
        XCTAssertNil(event.memories.first?.videoData)
    }

    @MainActor
    func testRestoringAnOriginalVersionBackupWithNoMediaFields() async throws {
        let item = CountdownEvent(title: "Saved trip", targetDate: Date())
        let encoded = try DaymarkBackup(events: [item]).encoded()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var records = try XCTUnwrap(json["records"] as? [[String: Any]])
        records[0]["businessDaysOnly"] = true
        json["version"] = 1
        json["records"] = records
        let data = try JSONSerialization.data(withJSONObject: json)
        let backup = try DaymarkBackup.decode(data)
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: CountdownEvent.self, MemoryEntry.self, configurations: config)
        XCTAssertEqual(try backup.restore(in: container.mainContext), 1)
        let row = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<CountdownEvent>()).first)
        XCTAssertEqual(row.id, item.id)
        XCTAssertNil(row.photoZoom)
    }
}

// Exact persistent shape shipped before coordinates, zoom and memory media.
private enum PreviousVersion {
    @Model
    final class CountdownEvent {
        @Attribute(.unique) var id: UUID
        var title: String
        var shortLabel = ""
        var notes = ""
        var targetDate: Date
        var createdAt: Date
        var allDay = true
        var recurrence = "once"
        var timeZoneID: String
        var calendarSystem = "gregorian"
        var businessDaysOnly = false
        var location = ""
        var backgroundMode = "auto"
        var accentHex = "EC4899"
        @Attribute(.externalStorage) var photoData: Data?
        var photoFocalX = 0.5
        var photoFocalY = 0.5
        var notificationsEnabled = false
        var reminderOffsets: [Int] = [0] // Calendar days before each occurrence.
        var timeSensitive = false
        var isPrivate = false
        var isShared = false
        var sharedOwner: String?
        var sharedRecordName: String?
        var isPinned = false
        var isArchived = false
        var archivedDate: Date?
        @Relationship(deleteRule: .cascade, inverse: \MemoryEntry.event)
        var memories: [MemoryEntry] = []

        init(title: String, targetDate: Date) {
            self.id = UUID()
            self.title = title
            self.targetDate = targetDate
            self.createdAt = Date()
            self.timeZoneID = TimeZone.current.identifier
        }
    }

    @Model
    final class MemoryEntry {
        @Attribute(.unique) var id: UUID
        var date: Date
        var text: String
        var event: CountdownEvent?

        init(date: Date, text: String) {
            self.id = UUID()
            self.date = date
            self.text = text
        }
    }
}
