import Foundation
import UserNotifications
import XCTest
@testable import Daymark

final class AlertTests: XCTestCase {
    private func date(_ timestamp: String) -> Date {
        ISO8601DateFormatter().date(from: timestamp)!
    }

    private func event(_ target: String, offsets: [Int] = [0]) -> CountdownEvent {
        let item = CountdownEvent(title: "Flight MH70", targetDate: date(target))
        item.notificationsEnabled = true
        item.timeZoneID = "UTC"
        item.reminderOffsets = offsets
        return item
    }

    func testAllDayUsesNineInTimeZoneAndSkipsInvalidOrPassedOffsets() {
        let item = event("2025-03-10T00:00:00Z", offsets: [-1, 0, 1, 1, 7, 86_400])
        item.timeZoneID = "Asia/Tokyo"
        let before = date("2025-03-08T21:00:00Z")
        let alerts = DaymarkReminder.schedule(events: [item], now: before)
        XCTAssertEqual(alerts.map(\.offset), [1, 0])
        XCTAssertEqual(alerts.map(\.fireDate), [date("2025-03-09T00:00:00Z"), date("2025-03-10T00:00:00Z")])
        let today = date("2025-03-10T01:00:00Z")
        XCTAssertTrue(DaymarkReminder.schedule(events: [item], now: today).isEmpty)
    }

    func testExactOffsetsAreCalendarDaysAcrossDST() throws {
        let item = event("2025-03-09T16:15:00Z", offsets: [1, 0])
        item.allDay = false
        item.reminderMinuteOfDay = 12 * 60 + 15
        item.timeZoneID = "America/New_York"
        let plan = DaymarkReminder.schedule(events: [item], now: date("2025-03-07T12:00:00Z"))
        XCTAssertEqual(plan.map(\.fireDate), [date("2025-03-08T17:15:00Z"), item.targetDate])
        let first = try XCTUnwrap(plan.first)
        let trigger = try XCTUnwrap(first.request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertEqual(trigger.dateComponents.date, first.fireDate)
        XCTAssertFalse(trigger.repeats)
    }

    func testWeeklyDuplicateTimesCollapseAndOtherEventsAreIncludedInGlobalLimit() {
        let recurring = event("2025-04-04T00:00:00Z", offsets: [0, 7])
        recurring.recurrence = "weekly"
        let earlier = event("2025-04-02T12:00:00Z")
        let now = date("2025-04-01T00:00:00Z")
        let plan = DaymarkReminder.schedule(events: [recurring, earlier], now: now)
        XCTAssertEqual(plan.count, 60)
        XCTAssertEqual(plan.first?.eventID, earlier.id)
        XCTAssertEqual(Set(plan.map(\.fireDate)).count, 60)
        XCTAssertEqual(plan.map(\.fireDate), plan.map(\.fireDate).sorted())
        XCTAssertTrue(plan.allSatisfy { $0.offset == 0 })
    }

    func testLongerLeadTimeInLaterCycleCanPrecedeCurrentCycle() {
        let item = event("2025-04-04T00:00:00Z", offsets: [0, 30])
        item.recurrence = "weekly"
        let plan = DaymarkReminder.schedule(events: [item], now: date("2025-04-01T00:00:00Z"), limit: 1)
        XCTAssertEqual(plan.first?.fireDate, date("2025-04-02T09:00:00Z"))
        XCTAssertEqual(plan.first?.offset, 30)
    }

    func testPrivateReminderRedactsTitleAndPreservesDeepLink() throws {
        let item = event("2025-12-01T00:00:00Z")
        item.isPrivate = true
        item.timeSensitive = true
        let now = date("2025-11-01T00:00:00Z")
        let first = try XCTUnwrap(DaymarkReminder.schedule(events: [item], now: now).first)
        let content = first.request.content
        XCTAssertNil(first.publicTitle)
        XCTAssertFalse(content.title.contains(item.title))
        XCTAssertFalse(content.body.contains(item.title))
        XCTAssertEqual(content.userInfo["eventID"] as? String, item.id.uuidString)
        XCTAssertEqual(content.interruptionLevel, .timeSensitive)
    }

    func testCustomReminderTimeAppliesToEveryOffsetAndTimedEventsDefaultToNine() {
        let item = event("2027-02-09T08:00:00Z", offsets: [0, 1])
        item.allDay = false
        let now = date("2027-02-07T00:00:00Z")
        let initial = DaymarkReminder.schedule(events: [item], now: now)
        XCTAssertEqual(initial.map(\.fireDate), [date("2027-02-08T09:00:00Z"), date("2027-02-09T09:00:00Z")])
        item.reminderMinuteOfDay = 18 * 60 + 45
        let adjusted = DaymarkReminder.schedule(events: [item], now: now)
        XCTAssertEqual(adjusted.map(\.fireDate), [date("2027-02-08T18:45:00Z"), date("2027-02-09T18:45:00Z")])
        XCTAssertEqual(DaymarkReminder.schedule(events: [item], now: date("2027-02-09T11:00:00Z")).count, 1)
    }

    func testDisabledArchivedAndPastEventsExcluded() {
        let archived = event("2025-12-01T00:00:00Z")
        archived.isArchived = true
        let inactive = event("2025-11-01T00:00:00Z")
        inactive.notificationsEnabled = false
        let past = event("2025-01-01T00:00:00Z")
        let now = date("2025-10-01T00:00:00Z")
        XCTAssertTrue(DaymarkReminder.schedule(events: [archived, inactive, past], now: now).isEmpty)
    }
}
