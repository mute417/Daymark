import Foundation
import UserNotifications

struct DaymarkReminder {
    static let prefix = "daymark.reminder."

    let eventID: UUID
    let fireDate: Date
    let offset: Int
    let publicTitle: String?
    let timeSensitive: Bool

    var identifier: String {
        let visibility = publicTitle == nil ? "private" : "public"
        return "\(Self.prefix)\(eventID.uuidString).\(visibility).\(Int(fireDate.timeIntervalSince1970))"
    }

    var request: UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = publicTitle ?? "Daymark"
        if publicTitle == nil {
            content.body = "You have a private countdown reminder."
        } else {
            switch offset {
            case 0: content.body = "Your countdown is here!"
            case 1: content.body = "Tomorrow is the day."
            default: content.body = "\(offset) days to go."
            }
        }
        content.sound = .default
        content.interruptionLevel = timeSensitive ? .timeSensitive : .active
        content.userInfo = ["eventID": eventID.uuidString]
        // The instant was computed in the event's local calendar. Use absolute
        // UTC components so travel and repeated local hours never shift it.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let components = utc.dateComponents(
            [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }

    static func schedule(events: [CountdownEvent], now: Date, limit: Int = 60) -> [DaymarkReminder] {
        guard limit > 0 else { return [] }
        var plan: [DaymarkReminder] = []
        var seen: Set<String> = []
        for event in events where event.notificationsEnabled && !event.isArchived {
            let offsets = Set(event.reminderOffsets).intersection([0, 1, 3, 7, 30]).sorted(by: >)
            guard let longest = offsets.first else { continue }
            let calendar = event.eventCalendar
            var target = event.occurrence(at: now)
            while true {
                let localTime = event.allDay
                    ? calendar.date(bySettingHour: 9, minute: 0, second: 0, of: target)
                    : target
                guard let base = localTime,
                      let earliest = calendar.date(byAdding: .day, value: -longest, to: base) else { break }
                // A later recurrence may have a longer lead time. Stop only
                // when even its earliest possible alert falls outside the plan.
                if plan.count == limit && earliest > plan[limit - 1].fireDate { break }

                for offset in offsets {
                    guard let date = calendar.date(byAdding: .day, value: -offset, to: base) else { continue }
                    let fire = Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
                    guard fire > now else { continue }
                    let reminder = DaymarkReminder(
                        eventID: event.id, fireDate: fire, offset: offset,
                        publicTitle: event.isPrivate ? nil : event.title,
                        timeSensitive: event.timeSensitive
                    )
                    // Weekly "at time" and "7 days before" can coincide.
                    if seen.insert(reminder.identifier).inserted { plan.append(reminder) }
                }
                plan.sort {
                    if $0.fireDate == $1.fireDate { return $0.identifier < $1.identifier }
                    return $0.fireDate < $1.fireDate
                }
                if plan.count > limit { plan.removeLast(plan.count - limit) }
                guard event.recurrence != "once",
                      let tomorrow = calendar.date(byAdding: .day, value: 1, to: target) else { break }
                let next = event.occurrence(at: tomorrow)
                guard next > target else { break }
                target = next
            }
        }
        return plan
    }
}

@MainActor
final class DaymarkAlerts {
    static let shared = DaymarkAlerts()
    private let center = UNUserNotificationCenter.current()
    private var pendingRefresh: Task<Void, Error>?

    private struct PermissionDenied: LocalizedError {
        var errorDescription: String? {
            "Allow Daymark notifications in Settings to receive countdown alerts."
        }
    }

    private func canNotify(requestPermission: Bool) async throws -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined:
            guard requestPermission else { return false }
            if try await center.requestAuthorization(options: [.alert, .sound]) { return true }
            throw PermissionDenied()
        default:
            guard requestPermission else { return false }
            throw PermissionDenied()
        }
    }

    func refresh(events: [CountdownEvent], enabled: Bool, requestPermission: Bool) async throws {
        let plan = enabled ? DaymarkReminder.schedule(events: events, now: Date()) : []
        let publicIDs = Set(events.filter { !$0.isPrivate && !$0.isArchived }.map { $0.id.uuidString })
        // Serialize edits, lifecycle callbacks and permission prompts to avoid
        // a slower old refresh restoring a reminder that was just switched off.
        let previous = pendingRefresh
        let work = Task {
            _ = try? await previous?.value
            try await self.apply(plan, publicIDs: publicIDs, requestPermission: requestPermission)
        }
        pendingRefresh = work
        try await work.value
    }

    private func apply(_ plan: [DaymarkReminder], publicIDs: Set<String>, requestPermission: Bool) async throws {
        let desired = Set(plan.map(\.identifier))
        let pending = await center.pendingNotificationRequests()
        let obsolete = pending.filter { request in
            if request.identifier == "daymark.test",
               let id = request.content.userInfo["eventID"] as? String {
                return !publicIDs.contains(id) && request.content.title != "Daymark"
            }
            return request.identifier.hasPrefix(DaymarkReminder.prefix) && !desired.contains(request.identifier)
        }
        center.removePendingNotificationRequests(withIdentifiers: obsolete.map(\.identifier))
        // Remove past banners that might still display a title after an event
        // is locked, archived or deleted.
        let delivered = await center.deliveredNotifications()
        let hidden = delivered.compactMap { notification -> String? in
            let request = notification.request
            guard let id = request.content.userInfo["eventID"] as? String,
                  !publicIDs.contains(id) else { return nil }
            return request.identifier
        }
        center.removeDeliveredNotifications(withIdentifiers: hidden)
        guard !plan.isEmpty, try await canNotify(requestPermission: requestPermission) else { return }
        let existing = Dictionary(uniqueKeysWithValues: pending.map { ($0.identifier, $0.content) })
        var firstError: Error?
        for reminder in plan where reminder.fireDate > Date() {
            let request = reminder.request
            if let old = existing[request.identifier],
               old.title == request.content.title, old.body == request.content.body,
               old.interruptionLevel == request.content.interruptionLevel { continue }
            do {
                try await center.add(request)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
    }

    func test(event: CountdownEvent?) async throws {
        guard try await canNotify(requestPermission: true) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Daymark"
        content.body = "This is a test notification."
        content.sound = .default
        if let event {
            content.userInfo = ["eventID": event.id.uuidString]
            if !event.isPrivate { content.title = event.title }
            content.interruptionLevel = event.timeSensitive ? .timeSensitive : .active
        }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        try await center.add(UNNotificationRequest(identifier: "daymark.test", content: content, trigger: trigger))
    }
}
