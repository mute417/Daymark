import Foundation

extension CountdownEvent {
    static func calendar(system: String, timeZoneID: String) -> Calendar {
        let identifier: Calendar.Identifier
        switch system {
        case "chinese": identifier = .chinese
        case "islamic": identifier = .islamic
        case "indian": identifier = .indian
        default: identifier = .gregorian
        }
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: timeZoneID) ?? .current
        return calendar
    }

    var eventCalendar: Calendar {
        Self.calendar(system: calendarSystem, timeZoneID: timeZoneID)
    }

    func occurrence(at now: Date) -> Date {
        cycle(at: now).next
    }

    // Preserve older manually archived records. New one-time events stay on
    // the timeline for one local calendar day, including across DST changes.
    func isMemory(at now: Date) -> Bool {
        if isArchived { return true }
        guard recurrence == "once" else { return false }
        let calendar = eventCalendar
        let start = allDay ? calendar.startOfDay(for: targetDate) : targetDate
        guard let cutoff = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
        return now >= cutoff
    }

    var reminderTime: Int {
        guard let minute = reminderMinuteOfDay, (0..<1440).contains(minute) else { return 9 * 60 }
        return minute
    }

    func isUpcoming(at now: Date) -> Bool {
        upcomingOccurrence(at: now) != nil
    }

    func upcomingOccurrence(at now: Date) -> Date? {
        guard !isArchived else { return nil }
        let date = occurrence(at: now)
        return date >= (allDay ? eventCalendar.startOfDay(for: now) : now) ? date : nil
    }

    // Adding repeated months to the original anchor keeps a Jan 31 event
    // on Mar 31, even though its February occurrence has a shorter month.
    private func cycle(at now: Date) -> (previous: Date?, next: Date) {
        let calendar = eventCalendar
        let original = isArchived ? (archivedDate ?? targetDate) : targetDate
        let anchor = allDay ? calendar.startOfDay(for: original) : original
        let cutoff = allDay ? calendar.startOfDay(for: now) : now
        guard !isArchived, anchor < cutoff else { return (nil, anchor) }

        let component: Calendar.Component
        let stride: Int
        switch recurrence {
        case "weekly": component = .day; stride = 7
        case "monthly": component = .month; stride = 1
        case "yearly": component = .year; stride = 1
        default: return (nil, anchor)
        }

        func date(_ index: Int) -> Date? {
            guard let result = calendar.date(byAdding: component, value: stride * index, to: anchor) else {
                return nil
            }
            return allDay ? calendar.startOfDay(for: result) : result
        }

        let units = calendar.dateComponents([component], from: anchor, to: cutoff).value(for: component) ?? 0
        var index = max(1, units / stride)
        // Calendar components can be inexact at leap months and DST transitions.
        while index > 1, let previous = date(index - 1), previous >= cutoff {
            index -= 1
        }
        var previous = date(index - 1) ?? anchor
        while let candidate = date(index), candidate > previous {
            if candidate >= cutoff { return (previous, candidate) }
            previous = candidate
            index += 1
        }
        return (nil, anchor)
    }

    func daysRemaining(at now: Date) -> Int {
        let calendar = eventCalendar
        let today = calendar.startOfDay(for: now)
        let target = calendar.startOfDay(for: occurrence(at: now))
        return calendar.dateComponents([.day], from: today, to: target).day ?? 0
    }

    func progress(at now: Date) -> Double {
        let interval = cycle(at: now)
        if now >= interval.next { return 1 }
        let start = max(createdAt, interval.previous ?? createdAt)
        guard now > start else { return 0 }
        return min(1, now.timeIntervalSince(start) / interval.next.timeIntervalSince(start))
    }
}
