import AppIntents
import Foundation

/// Accept a Notes body or text selected in any mail app via the Shortcuts
/// share sheet. Reviewing and saving takes place behind the app lock.
struct ImportTextIntent: AppIntent {
    static var title: LocalizedStringResource = "Import Text into Daymark"
    static var description = IntentDescription("Send note or email text to Daymark for review.")
    static var openAppWhenRun = true

    @Parameter(title: "Note or email text") var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let item = try InboxItem(text: text)
        try ImportInbox.app.save(item)
        OpenRequests.shared.importID = item.id
        return .result()
    }
}
