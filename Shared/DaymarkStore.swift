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
    var location = ""
    var latitude: Double?
    var longitude: Double?
    var locationAddress: String?
    var backgroundMode = "auto"
    var accentHex = "EC4899"
    @Attribute(.externalStorage) var photoData: Data?
    var photoFocalX = 0.5
    var photoFocalY = 0.5
    var photoZoom: Double?
    var notificationsEnabled = false
    var reminderMinuteOfDay: Int?
    var allowsCelebration: Bool?
    var reminderOffsets: [Int] = [0] // Calendar days before each occurrence.
    var timeSensitive = false
    // Retain the exclusion from widgets, Siri and sharing for pre-1.1 private events.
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
    @Attribute(.externalStorage) var photoData: Data?
    @Attribute(.externalStorage) var videoData: Data?
    var videoExtension: String?
    var videoPoster: Data?
    var event: CountdownEvent?

    init(date: Date, text: String) {
        self.id = UUID()
        self.date = date
        self.text = text
    }
}

enum DaymarkStore {
    static let groupID = DaymarkGroup.shared.id
    private static var groupURL: URL? { DaymarkGroup.shared.url }

    static var hasSharedContainer: Bool { groupURL != nil }

    static func makeContainer() throws -> ModelContainer {
        let schema = Schema([CountdownEvent.self, MemoryEntry.self])
        // A newly provisioned App Group may contain only the top-level
        // directory. Set it up before SwiftData opens the store.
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
        // A previously app-only installation may be re-signed with an App
        // Group. Keep its current database if no shared store exists yet.
        // Both locations can drive the public snapshot through WidgetFeed.
        if group != nil && !FileManager.default.fileExists(atPath: configuration.url.path) {
            let local = ModelConfiguration("Daymark", schema: schema, groupContainer: .none, cloudKitDatabase: .none)
            if FileManager.default.fileExists(atPath: local.url.path) {
                return try ModelContainer(for: schema, configurations: [local])
            }
        }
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
