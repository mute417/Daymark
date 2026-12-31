import Foundation

/// Small, version-independent snapshot. WidgetKit never has to open or
/// migrate a live SwiftData database, load media, or read a private record.
struct WidgetFeed: Codable {
    struct Item: Codable {
        let id: UUID
        let title, shortLabel, recurrence, calendarSystem, timeZoneID, accentHex: String
        let targetDate, createdAt: Date
        let allDay, useColor: Bool

        init(_ item: CountdownEvent) {
            id = item.id
            title = item.title
            shortLabel = item.shortLabel
            recurrence = item.recurrence
            calendarSystem = item.calendarSystem
            timeZoneID = item.timeZoneID
            accentHex = item.accentHex
            targetDate = item.targetDate
            createdAt = item.createdAt
            allDay = item.allDay
            useColor = item.backgroundMode == "color"
        }

        func event() -> CountdownEvent {
            let result = CountdownEvent(title: title, targetDate: targetDate)
            result.id = id
            result.shortLabel = shortLabel
            result.createdAt = createdAt
            result.recurrence = recurrence
            result.calendarSystem = calendarSystem
            result.timeZoneID = timeZoneID
            result.allDay = allDay
            result.accentHex = accentHex
            if useColor { result.backgroundMode = "color" }
            return result
        }
    }

    let enabled: Bool
    let items: [Item]

    init(_ events: [CountdownEvent], enabled: Bool) {
        self.enabled = enabled
        items = enabled ? events.filter { !$0.isPrivate && !$0.isMemory(at: .now) }.map(Item.init) : []
    }

    static var url: URL? { DaymarkGroup.shared.url?.appendingPathComponent("Daymark-widget-v1.json") }

    static func publish(_ events: [CountdownEvent], enabled: Bool, to destination: URL? = url) throws {
        guard let destination else { return }
        let data = try JSONEncoder().encode(WidgetFeed(events, enabled: enabled))
        if (try? Data(contentsOf: destination)) == data { return }
        try data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func read(from url: URL) throws -> WidgetFeed {
        try JSONDecoder().decode(WidgetFeed.self, from: Data(contentsOf: url))
    }
}
