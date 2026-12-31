import EventKit
import CoreLocation
import Foundation
import UniformTypeIdentifiers

enum ImportFailure: String, LocalizedError {
    case calendarAccess = "Allow full calendar access for Daymark in Settings to choose an event."
    case reminderAccess = "Allow Reminders access for Daymark in Settings to choose a reminder."
    case remindersUnavailable = "Reminders could not be loaded. Try again later."
    case invalidBackup = "Choose a valid Daymark JSON backup."
    case unreadable = "Choose an unlocked PDF with selectable text, an ICS calendar or a plain text document."
    case tooLarge = "Choose a smaller document. Text and calendars can be up to 8 MB and PDFs can be up to 32 MB."

    var errorDescription: String? { rawValue }
}

/// Only create a SwiftData model after the user chooses a date.
enum DateSources {
    static func calendar() async throws -> [ImportedDate] {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw ImportFailure.calendarAccess }
        let today = Calendar.current.startOfDay(for: .now)
        let end = Calendar.current.date(byAdding: .year, value: 1, to: today) ?? today
        let query = store.predicateForEvents(withStart: today, end: end, calendars: nil)
        return store.events(matching: query).compactMap { event -> ImportedDate? in
            guard let start = event.startDate, start >= today, event.status != .canceled else { return nil }
            return ImportedDate(title: event.title ?? "Calendar event", date: start, allDay: event.isAllDay,
                                zone: event.isAllDay ? .current : (event.timeZone ?? .current),
                                location: event.location ?? "",
                                point: (event.structuredLocation?.geoLocation).flatMap { MapPoint($0.coordinate) },
                                notes: event.notes ?? "")
        }.sorted { $0.date < $1.date }
    }

    static func reminders() async throws -> [ImportedDate] {
        let store = EKEventStore()
        guard try await store.requestFullAccessToReminders() else { throw ImportFailure.reminderAccess }
        let query = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let results: [EKReminder]? = await withCheckedContinuation { continuation in
            _ = store.fetchReminders(matching: query) { reminders in
                continuation.resume(returning: reminders)
            }
        }
        guard let results else { throw ImportFailure.remindersUnavailable }
        return results.compactMap { reminder -> ImportedDate? in
            guard let components = reminder.dueDateComponents else { return nil }
            var calendar = components.calendar ?? Calendar(identifier: .gregorian)
            calendar.timeZone = components.timeZone ?? .current
            guard let date = calendar.date(from: components) else { return nil }
            return ImportedDate(title: reminder.title ?? "Reminder", date: date,
                                allDay: components.hour == nil, zone: calendar.timeZone,
                                location: reminder.location ?? "", notes: reminder.notes ?? "")
        }.sorted { $0.date < $1.date }
    }

    enum Document: Sendable {
        case dates([ImportedDate])
        case backup(DaymarkBackup)
    }

    static func document(at url: URL) async throws -> Document {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fileType = url.pathExtension.lowercased()
        if fileType == "json" {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return .backup(try DaymarkBackup.decode(data))
        }
        let text = try extract(url)
        if fileType == "ics" || text.contains("BEGIN:VCALENDAR") {
            return .dates(CalendarFile.parse(text))
        }
        return .dates(try await detect(in: text))
    }

    static func readText(at url: URL) async throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try extract(url)
    }

    private static func extract(_ url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        let type = UTType(filenameExtension: ext) ?? .plainText
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= (type.conforms(to: .pdf) ? 32_000_000 : 8_000_000) else { throw ImportFailure.tooLarge }
        let text = try IncomingText.read(Data(contentsOf: url, options: .mappedIfSafe), type: type)
        guard !text.isEmpty else { throw ImportFailure.unreadable }
        return text
    }

    private static let dateDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

    static func detect(in input: String) async throws -> [ImportedDate] {
        let text = String(input.prefix(150_000)) as NSString
        guard let detector = dateDetector else { throw ImportFailure.unreadable }
        let matches = detector.matches(in: text as String, options: [], range: NSRange(location: 0, length: text.length))
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "–—-|:,•"))
        let firstLine = text.substring(with: text.lineRange(for: NSRange(location: 0, length: 0)))
            .trimmingCharacters(in: trim)
        return matches.compactMap { match -> ImportedDate? in
            guard let date = match.date else { return nil }
            let matched = text.substring(with: match.range)
            let line = text.substring(with: text.lineRange(for: match.range))
            let label = line.replacingOccurrences(of: matched, with: "").trimmingCharacters(in: trim)
            let title = label.isEmpty ? firstLine : label
            let time = matched.range(
                of: #"\d:\d|\d\s*[ap]\.?m|\b(noon|midnight)\b"#, options: [.regularExpression, .caseInsensitive]
            )
            return ImportedDate(title: title.isEmpty ? "New event" : String(title.prefix(90)),
                                date: date, allDay: time == nil, zone: match.timeZone ?? .current)
        }
    }
}
