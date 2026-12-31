import CoreTransferable
import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let daymarkICS = UTType(filenameExtension: "ics") ?? .calendarEvent
}

struct ImportedDate: Identifiable, Sendable {
    var id = UUID()
    var title: String
    var date: Date
    var allDay = true
    var zone = TimeZone.current
    var location = ""
    var point: MapPoint?
    var notes = ""
    var recurrence = "once"

    @MainActor
    func draft() -> CountdownEvent {
        let event = CountdownEvent(title: title, targetDate: date)
        event.allDay = allDay
        event.timeZoneID = zone.identifier
        event.place = EventPlace(name: location, point: point)
        event.notes = notes
        event.recurrence = recurrence
        return event
    }
}

/// A calendar snapshot exports one occurrence per countdown. Recurrence in a
/// non-Gregorian calendar cannot generally be expressed as an iCalendar RRULE.
struct CalendarFile: Transferable {
    let dates: [ImportedDate]
    let exportedAt: Date

    @MainActor
    init(events: [CountdownEvent], now: Date = .now) {
        exportedAt = now
        dates = events.map {
            ImportedDate(id: $0.id, title: $0.title, date: $0.occurrence(at: now),
                         allDay: $0.allDay, zone: $0.eventCalendar.timeZone,
                         location: $0.location, point: $0.place.point, notes: $0.notes)
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation<Self>(exportedContentType: .daymarkICS) { file in
            Data(file.contents().utf8)
        }
        .suggestedFileName("Daymark.ics")
    }

    private static func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter
    }

    func contents() -> String {
        let utc = Self.formatter()
        let stamp = utc.string(from: exportedAt)
        let local = Self.formatter()
        local.dateFormat = "yyyyMMdd"
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Daymark//Countdowns//EN"]
        for item in dates {
            lines += ["BEGIN:VEVENT", "UID:\(item.id.uuidString)@daymark", "DTSTAMP:\(stamp)"]
            if item.allDay {
                local.timeZone = item.zone
                lines.append("DTSTART;VALUE=DATE:" + local.string(from: item.date))
            } else {
                lines.append("DTSTART:" + utc.string(from: item.date))
            }
            lines.append("SUMMARY:" + Self.escape(item.title))
            if !item.notes.isEmpty { lines.append("DESCRIPTION:" + Self.escape(item.notes)) }
            if !item.location.isEmpty { lines.append("LOCATION:" + Self.escape(item.location)) }
            if let point = item.point {
                lines.append("GEO:" + point.coordinates.replacingOccurrences(of: ",", with: ";"))
            }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.map(Self.fold).joined(separator: "\r\n") + "\r\n"
    }

    // RFC 5545 limits each physical line to 75 octets including continuation space.
    private static func fold(_ line: String) -> String {
        guard line.utf8.count > 75 else { return line }
        var result = ""
        var width = 0
        for scalar in line.unicodeScalars {
            let size = String(scalar).utf8.count
            if width + size > 75 {
                result += "\r\n "
                width = 1
            }
            result.unicodeScalars.append(scalar)
            width += size
        }
        return result
    }

    private static func escape(_ string: String) -> String {
        string.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines).joined(separator: "\\n")
    }

    private static func unescape(_ string: String) -> String {
        var result = ""
        var chars = string.makeIterator()
        while let char = chars.next() {
            if char == "\\", let next = chars.next() {
                result.append(next == "n" || next == "N" ? "\n" : next)
            } else {
                result.append(char)
            }
        }
        return result
    }

    static func parse(_ text: String, localZone: TimeZone = .current) -> [ImportedDate] {
        let formatter = Self.formatter()
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
            .components(separatedBy: "\n")
        var items: [ImportedDate] = []
        var fields: [String: String] = [:]
        var inEvent = false
        var nested = 0
        for line in lines {
            if line.uppercased() == "BEGIN:VEVENT" {
                fields = [:]
                nested = 0
                inEvent = true
                continue
            }
            guard inEvent, let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].split(separator: ";")
            guard let name = key.first?.uppercased() else { continue }
            let value = String(line[line.index(after: colon)...])
            if name == "BEGIN" { nested += 1 }
            if nested > 0 {
                if name == "END" { nested -= 1 }
                continue
            }
            if name == "DTSTART" {
                if let parameter = key.first(where: { $0.uppercased().hasPrefix("TZID=") }) {
                    fields["TZID"] = String(parameter.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                }
            }
            fields[name] = value
            guard name == "END", value.uppercased() == "VEVENT" else { continue }
            inEvent = false
            guard let start = fields["DTSTART"], fields["STATUS"]?.uppercased() != "CANCELLED" else { continue }
            let zone = fields["TZID"].flatMap { TimeZone(identifier: $0) } ?? localZone
            let utc = start.hasSuffix("Z")
            let raw = utc ? String(start.dropLast()) : start
            let allDay = raw.count == 8
            formatter.dateFormat = allDay ? "yyyyMMdd" : (raw.count == 13 ? "yyyyMMdd'T'HHmm" : "yyyyMMdd'T'HHmmss")
            formatter.timeZone = utc ? TimeZone(secondsFromGMT: 0) : zone
            guard let date = formatter.date(from: raw) else { continue }
            let title = unescape(fields["SUMMARY"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var entry = ImportedDate(
                title: title.isEmpty ? "Calendar event" : title,
                date: date, allDay: allDay, zone: zone,
                location: unescape(fields["LOCATION"] ?? ""), notes: unescape(fields["DESCRIPTION"] ?? "")
            )
            if let parts = fields["GEO"]?.components(separatedBy: ";"), parts.count == 2 {
                entry.point = MapPoint(latitude: Double(parts[0]), longitude: Double(parts[1]))
            }
            // Do not turn finite or complex recurrence rules into infinite series.
            if let rule = fields["RRULE"]?.uppercased(), ["FREQ=WEEKLY", "FREQ=MONTHLY", "FREQ=YEARLY"].contains(rule) {
                entry.recurrence = String(rule.dropFirst(5)).lowercased()
            }
            items.append(entry)
        }
        return items
    }
}
