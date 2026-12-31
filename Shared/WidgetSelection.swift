import Foundation

/// A single Edit Widget field can carry a standalone countdown without
/// needing access to the app's container, clipboard, or a network service.
enum WidgetSelection {
    static func text(for event: CountdownEvent) -> String? {
        guard !event.isPrivate, !event.isMemory(at: .now) else { return nil }
        let zone = event.eventCalendar.timeZone
        let date = formatter(zone, allDay: event.allDay).string(from: event.targetDate)
        let title = event.title.replacingOccurrences(of: "|", with: "·")
            .replacingOccurrences(of: "\n", with: " ")
        return [date, title, zone.identifier, event.recurrence, event.calendarSystem].joined(separator: " | ")
    }

    static func event(from input: String) -> CountdownEvent? {
        guard input.utf8.count <= 4096 else { return nil }
        let parts = input.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard (2...5).contains(parts.count), !parts[1].isEmpty else { return nil }
        let zone = parts.count > 2 ? TimeZone(identifier: parts[2]) : TimeZone.current
        guard let zone else { return nil }
        let allDay = !parts[0].contains(":")
        let format = formatter(zone, allDay: allDay)
        guard let date = format.date(from: parts[0]), format.string(from: date) == parts[0] else { return nil }
        let event = CountdownEvent(title: parts[1], targetDate: date)
        event.allDay = allDay
        event.timeZoneID = zone.identifier
        if parts.count > 3, ["weekly", "monthly", "yearly"].contains(parts[3]) { event.recurrence = parts[3] }
        if parts.count > 4, ["chinese", "islamic", "indian"].contains(parts[4]) { event.calendarSystem = parts[4] }
        return event
    }

    private static func formatter(_ zone: TimeZone, allDay: Bool) -> DateFormatter {
        let value = DateFormatter()
        value.locale = Locale(identifier: "en_US_POSIX")
        value.calendar = Calendar(identifier: .gregorian)
        value.timeZone = zone
        value.dateFormat = allDay ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm"
        value.isLenient = false
        return value
    }
}
