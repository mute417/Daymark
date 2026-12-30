import Foundation
import SwiftData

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

enum DaymarkStore {
    static let groupID = Bundle.main.object(forInfoDictionaryKey: "DaymarkAppGroup") as? String
        ?? "group.com.daymark.app"

    private static var groupURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    static var hasSharedContainer: Bool { groupURL != nil }

    static func makeContainer() throws -> ModelContainer {
        let schema = Schema([CountdownEvent.self, MemoryEntry.self])
        // A newly provisioned App Group may contain only the top-level
        // directory. The widget can be the first process to open the store.
        let group = groupURL
        let support = group?.appending(path: "Library/Application Support", directoryHint: .isDirectory)
            ?? URL.applicationSupportDirectory
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        // App-only builds can be signed without the App Group. Never silently
        // replace an existing shared database if reading it fails.
        let configuration = ModelConfiguration(
            "Daymark",
            schema: schema,
            groupContainer: group != nil ? .identifier(groupID) : .none,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    static func publicAgenda(_ events: [CountdownEvent], at now: Date) -> [CountdownEvent] {
        events.compactMap { event -> (CountdownEvent, Date)? in
            guard !event.isPrivate, let date = event.upcomingOccurrence(at: now) else { return nil }
            return (event, date)
        }
        .sorted { lhs, rhs in
            if lhs.1 == rhs.1 { return lhs.0.createdAt < rhs.0.createdAt }
            return lhs.1 < rhs.1
        }
        .map { $0.0 }
    }
}
