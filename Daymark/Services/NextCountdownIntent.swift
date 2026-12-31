import AppIntents
import SwiftData

struct NextCountdownIntent: AppIntent {
    static var title: LocalizedStringResource = "Next countdown"
    static var description = IntentDescription("Read the next public countdown in Daymark.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard UserDefaults.standard.object(forKey: "daymark.previews") as? Bool != false else {
            return .result(dialog: "Open Daymark to see your countdowns.")
        }
        let container = try DaymarkStore.makeContainer()
        let all = try container.mainContext.fetch(FetchDescriptor<CountdownEvent>(
            sortBy: [SortDescriptor(\.targetDate)]
        ))
        let now = Date()
        guard let next = DaymarkStore.publicAgenda(all, at: now).first else {
            return .result(dialog: "You have no upcoming public countdowns.")
        }
        let reading = EventReading(next, at: now)
        let answer = "\(next.title), \(reading.date). \(reading.value) \(reading.unit)."
        return .result(dialog: "\(answer)")
    }
}

struct DaymarkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextCountdownIntent(),
                    phrases: ["What's next in \(.applicationName)", "My next \(.applicationName) countdown"],
                    shortTitle: "Next countdown", systemImageName: "calendar.badge.clock")
    }
}
