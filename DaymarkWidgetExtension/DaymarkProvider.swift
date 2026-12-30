import SwiftData
import SwiftUI
import WidgetKit

// Copy only the public fields the widget needs while the model context is alive.
struct WidgetCountdown: Identifiable {
    let id: UUID
    let title: String
    let shortLabel: String
    let dateLabel: String
    let days: Int
    let isToday: Bool
    let business: Bool
    let timerEnd: Date?
    let progress: Double
    let colors: [Color]
    let symbol: String

    var url: URL? { URL(string: "daymark://event/\(id.uuidString)") }
    var compactTitle: String { shortLabel.isEmpty ? title : shortLabel }
    var compactValue: String { isToday ? "Today" : "\(days)d" }
    var unit: String {
        if business { return days == 1 ? "biz day left" : "biz days left" }
        return days == 1 ? "day left" : "days left"
    }

    init(_ event: CountdownEvent, at date: Date) {
        let target = event.occurrence(at: date)
        let calendar = event.eventCalendar
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMM d")
        id = event.id
        title = event.title
        shortLabel = event.shortLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        dateLabel = formatter.string(from: target)
        days = event.daysRemaining(at: date)
        isToday = event.allDay && calendar.isDate(target, inSameDayAs: date)
        business = event.businessDaysOnly
        timerEnd = !event.allDay && target > date && target.timeIntervalSince(date) <= 86_400 ? target : nil
        progress = event.progress(at: date)
        colors = event.palette
        symbol = event.motif
    }
}

struct DaymarkEntry: TimelineEntry {
    let date: Date
    let items: [WidgetCountdown]
    var message: String = "Add a public countdown in Daymark."
}

struct DaymarkProvider: TimelineProvider {
    func placeholder(in context: Context) -> DaymarkEntry {
        let now = Date()
        let event = CountdownEvent(title: "Autumn trip", targetDate: now.addingTimeInterval(42 * 86_400))
        event.createdAt = now.addingTimeInterval(-60 * 86_400)
        return DaymarkEntry(date: now, items: [WidgetCountdown(event, at: now)])
    }

    func getSnapshot(in context: Context, completion: @escaping (DaymarkEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            completion(entries(start: Date(), limit: 1)[0])
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DaymarkEntry>) -> Void) {
        let start = Date()
        let timeline = entries(start: start, limit: 16)
        completion(Timeline(entries: timeline, policy: .after(start.addingTimeInterval(6 * 3600))))
    }

    private func entries(start: Date, limit: Int) -> [DaymarkEntry] {
        guard DaymarkStore.hasSharedContainer else {
            return [DaymarkEntry(date: start, items: [], message: "Connect the Daymark App Group to show countdowns.")]
        }
        do {
            let container = try DaymarkStore.makeContainer()
            let context = ModelContext(container)
            let descriptor = FetchDescriptor<CountdownEvent>(
                predicate: #Predicate { !$0.isPrivate && !$0.isArchived },
                sortBy: [SortDescriptor(\CountdownEvent.targetDate)]
            )
            let publicEvents = try context.fetch(descriptor)
            let horizon = start.addingTimeInterval(36 * 3600)
            var timeline: [DaymarkEntry] = []
            var date = start
            repeat {
                let agenda = DaymarkStore.publicAgenda(publicEvents, at: date).prefix(4)
                timeline.append(DaymarkEntry(date: date, items: agenda.map { WidgetCountdown($0, at: date) }))
                // Prepare the next day in each displayed time zone, and the
                // transitions into and out of an exact event's live timer.
                var next = horizon
                for event in agenda {
                    if let midnight = event.eventCalendar.dateInterval(of: .day, for: date)?.end {
                        next = min(next, midnight)
                    }
                    if !event.allDay {
                        let target = event.occurrence(at: date)
                        let timerStart = target.addingTimeInterval(-86_400)
                        next = min(next, timerStart > date ? timerStart : target.addingTimeInterval(1))
                    }
                }
                guard next > date else { break }
                date = next
            } while date < horizon && timeline.count < limit
            return timeline
        } catch {
            return [DaymarkEntry(date: start, items: [], message: "Open Daymark to check your countdowns.")]
        }
    }
}
