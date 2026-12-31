import Foundation
import AppIntents

/// A batch exists in memory only, until the review screen consumes it.
struct NotesBatch: Identifiable {
    let id = UUID()
    let texts: [String]
}

struct ScanNotesIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan Notes in Daymark"
    static var description = IntentDescription("Find upcoming dates in the text of notes selected by Shortcuts.")
    static var openAppWhenRun = true

    @Parameter(title: "Note bodies") var notes: [String]

    @MainActor
    func perform() async throws -> some IntentResult {
        OpenRequests.shared.notesBatch = NotesBatch(texts: notes)
        return .result()
    }
}

struct DateRecommendations: Sendable {
    private(set) var items: [ImportedDate] = []
    private var seen = Set<String>()
    private let start: Date

    init(now: Date = .now) { start = Calendar.current.startOfDay(for: now) }

    var sorted: [ImportedDate] { items.sorted { $0.date < $1.date } }

    mutating func add(text: String) async throws {
        try Task.checkCancellation()
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        let title = String(input.prefix(160).split(whereSeparator: \.isNewline).first?.prefix(90) ?? "")
        let dates: [ImportedDate]
        if input.contains("BEGIN:VCALENDAR") { dates = CalendarFile.parse(input) }
        else { dates = try await DateSources.detect(in: input) }
        for var date in dates where date.date >= start {
            // Keep only a small review label from each message. Whole
            // mailboxes and notes are never copied into the countdown store.
            if !title.isEmpty && !input.contains("BEGIN:VCALENDAR") {
                if date.title != title && date.title != "New event" { date.notes = String(date.title.prefix(140)) }
                date.title = title
            }
            let id = Self.key(date.title, at: date.date, allDay: date.allDay, zone: date.zone)
            if seen.insert(id).inserted { items.append(date) }
        }
    }

    static func key(_ title: String, at date: Date, allDay: Bool, zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let label = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if allDay {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return "\(label).\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        }
        return "\(label).\(Int(date.timeIntervalSince1970 / 60))"
    }

    static func scan(_ texts: [String], progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> MailReadReport {
        var dates = DateRecommendations()
        for (index, text) in texts.enumerated() {
            try await dates.add(text: text)
            if index % 10 == 0 { await progress(index + 1, dates.items.count) }
        }
        return MailReadReport(messages: texts.count, suggestions: dates.sorted)
    }

    static func scanFolder(_ root: URL, progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> MailReadReport {
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw ImportFailure.unreadable }
        let types: Set<String> = ["txt", "md", "markdown", "rtf", "html", "pdf", "eml", "ics"]
        var result = MailReadReport()
        var dates = DateRecommendations()
        while let url = files.nextObject() as? URL {
            try Task.checkCancellation()
            let ext = url.pathExtension.lowercased()
            guard types.contains(ext),
                  let properties = try? url.resourceValues(forKeys: Set(keys)),
                  properties.isRegularFile == true, properties.isSymbolicLink != true else { continue }
            do {
                let text: String
                if ext == "eml" {
                    let data = try Data(contentsOf: url, options: .mappedIfSafe)
                    guard let value = IncomingText.emailForScan(Data(data.prefix(131_072))) else { throw InboxError.noText }
                    text = value
                } else {
                    text = try await DateSources.readText(at: url)
                }
                try await dates.add(text: text)
                result.messages += 1
            } catch is CancellationError { throw CancellationError() }
            catch { result.unreadableFolders += 1 }
            await progress(result.messages, dates.items.count)
        }
        result.suggestions = dates.sorted
        return result
    }
}
