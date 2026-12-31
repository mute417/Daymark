import Foundation

/// The app can receive text from Shortcuts even on an app-only installation.
/// A share extension can write only to the common App Group.
struct InboxItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let created: Date
    let text: String

    var title: String {
        String(text.split(whereSeparator: \.isNewline).first?.prefix(90) ?? "Shared text")
    }

    init(text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw InboxError.noText }
        guard trimmed.utf8.count <= 1_000_000 else { throw InboxError.tooLarge }
        id = UUID()
        created = Date()
        self.text = trimmed
    }
}

enum InboxError: LocalizedError {
    case noGroup, noText, tooLarge
    var errorDescription: String? {
        switch self {
        case .noGroup: "The Daymark share extension needs the same App Group as the app. You can copy text into Import instead."
        case .noText: "Select text from your note or message, or share a PDF with readable text."
        case .tooLarge: "Select a shorter excerpt or a smaller attachment."
        }
    }
}

struct ImportInbox {
    let directory: URL

    static var app: ImportInbox {
        let root = DaymarkGroup.shared.url ?? URL.applicationSupportDirectory
        return ImportInbox(directory: root.appendingPathComponent("DaymarkInbox", isDirectory: true))
    }

    static func forExtension() throws -> ImportInbox {
        guard DaymarkGroup.shared.url != nil else { throw InboxError.noGroup }
        return app
    }

    private func url(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    func save(_ item: InboxItem) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(item).write(to: url(item.id), options: [.atomic, .completeFileProtection])
    }

    func items() throws -> [InboxItem] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                              options: .skipsHiddenFiles)
        return urls.filter { $0.pathExtension == "json" }.compactMap { url -> InboxItem? in
            guard let data = try? Data(contentsOf: url),
                  let item = try? JSONDecoder().decode(InboxItem.self, from: data),
                  item.id == UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
            return item
        }.sorted { $0.created > $1.created }
    }

    func remove(_ id: UUID) throws {
        try FileManager.default.removeItem(at: url(id))
    }
}
