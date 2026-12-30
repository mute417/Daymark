import Foundation
import SwiftData
import XCTest
@testable import Daymark

final class CountdownDateTests: XCTestCase {
    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, zone: String = "UTC") -> Date {
        let calendar = CountdownEvent.calendar(system: "gregorian", timeZoneID: zone)
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func event(_ target: Date, recurrence: String = "once") -> CountdownEvent {
        let event = CountdownEvent(title: "Countdown", targetDate: target)
        event.timeZoneID = "UTC"
        event.recurrence = recurrence
        return event
    }

    func testAllDayRepeatsAfterMidnightInEventTimeZone() {
        let tokyo = "Asia/Tokyo"
        let countdown = event(date(2025, 1, 15, 13, zone: tokyo), recurrence: "weekly")
        countdown.timeZoneID = tokyo
        let late = date(2025, 1, 15, 14) // 23:00 in Tokyo
        XCTAssertEqual(countdown.daysRemaining(at: late), 0)
        XCTAssertEqual(countdown.occurrence(at: late), date(2025, 1, 15, zone: tokyo))
        XCTAssertEqual(countdown.daysRemaining(at: late.addingTimeInterval(3600)), 6)
    }

    func testExactEventPreservesWallTimeAcrossDaylightSaving() {
        let zone = "America/New_York"
        let anchor = date(2025, 3, 2, 9, zone: zone)
        let countdown = event(anchor, recurrence: "weekly")
        countdown.allDay = false
        countdown.timeZoneID = zone
        XCTAssertEqual(countdown.occurrence(at: anchor), anchor)
        XCTAssertEqual(countdown.occurrence(at: anchor.addingTimeInterval(1)), date(2025, 3, 9, 9, zone: zone))
        XCTAssertEqual(countdown.daysRemaining(at: date(2025, 3, 8, 23, zone: zone)), 1)
    }

    func testMonthlyCountdownReturnsToOriginalDayAfterShortMonth() {
        let countdown = event(date(2024, 1, 31), recurrence: "monthly")
        XCTAssertEqual(countdown.occurrence(at: date(2024, 2, 4)), date(2024, 2, 29))
        XCTAssertEqual(countdown.occurrence(at: date(2024, 3, 1)), date(2024, 3, 31))
        XCTAssertEqual(countdown.occurrence(at: date(2025, 2, 1)), date(2025, 2, 28))
    }

    func testLeapAnniversaryAndSavedArchiveOccurrence() {
        let countdown = event(date(2020, 2, 29), recurrence: "yearly")
        XCTAssertEqual(countdown.occurrence(at: date(2023, 2, 1)), date(2023, 2, 28))
        countdown.archivedDate = countdown.occurrence(at: date(2024, 2, 1))
        countdown.isArchived = true
        XCTAssertEqual(countdown.occurrence(at: date(2025, 2, 1)), date(2024, 2, 29))
        XCTAssertFalse(countdown.isUpcoming(at: date(2024, 1, 1)))
        countdown.isArchived = false
        XCTAssertEqual(countdown.occurrence(at: date(2025, 2, 1)), date(2025, 2, 28))
    }

    func testAlternativeCalendarsUseTheirOwnMonths() throws {
        let start = date(2026, 1, 1)
        let systems: [(String, Calendar.Identifier)] = [
            ("gregorian", .gregorian), ("chinese", .chinese), ("islamic", .islamic), ("indian", .indian)
        ]
        for (name, id) in systems {
            let countdown = event(start, recurrence: "monthly")
            countdown.calendarSystem = name
            var reference = Calendar(identifier: id)
            reference.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
            let expected = try XCTUnwrap(reference.date(byAdding: .month, value: 1, to: start))
            XCTAssertEqual(countdown.eventCalendar.identifier, id)
            XCTAssertEqual(countdown.occurrence(at: date(2026, 1, 2)), expected)
        }
    }

    func testWeekdaysSkipWeekendsAndCountPastDatesWithSign() {
        let friday = date(2025, 1, 3)
        let monday = date(2025, 1, 6)
        let countdown = event(monday)
        countdown.businessDaysOnly = true
        XCTAssertEqual(countdown.daysRemaining(at: friday), 1)
        XCTAssertEqual(countdown.daysRemaining(at: monday), 0)
        XCTAssertEqual(countdown.daysRemaining(at: date(2025, 1, 20)), -10)
        countdown.targetDate = date(2025, 1, 5)
        XCTAssertEqual(countdown.daysRemaining(at: friday), 0)
        countdown.targetDate = date(2025, 1, 17)
        XCTAssertEqual(countdown.daysRemaining(at: friday), 10)
    }

    func testProgressClampsAndResetsEachCycle() {
        let countdown = event(date(2025, 1, 8), recurrence: "weekly")
        countdown.createdAt = date(2025, 1, 1)
        XCTAssertEqual(countdown.progress(at: date(2024, 12, 31)), 0)
        XCTAssertEqual(countdown.progress(at: date(2025, 1, 4, 12)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(countdown.progress(at: date(2025, 1, 8, 13)), 1)
        XCTAssertEqual(countdown.progress(at: date(2025, 1, 11, 12)), 0.5, accuracy: 0.0001)
    }

    func testPublicAgendaSortsByOccurrenceWithoutRevealingLockedEvents() {
        let now = date(2025, 2, 4, 12)
        let archived = event(date(2025, 2, 5))
        archived.isArchived = true
        let hidden = event(date(2025, 2, 5))
        hidden.isPrivate = true
        let past = event(date(2025, 2, 4, 11))
        past.allDay = false
        let today = event(date(2025, 2, 4))
        let later = event(date(2022, 2, 12), recurrence: "yearly")
        later.isPinned = true
        let soon = event(date(2025, 2, 6))
        let results = DaymarkStore.publicAgenda([later, past, today, hidden, archived, soon], at: now)
        XCTAssertEqual(results.map(\.id), [today.id, soon.id, later.id])
    }

    func testSwiftDataRoundTripAndCascade() throws {
        let schema = Schema([CountdownEvent.self, MemoryEntry.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let countdown = event(date(2025, 1, 1))
        countdown.reminderOffsets = [0, 1, 7]
        context.insert(countdown)
        let memory = MemoryEntry(date: countdown.targetDate, text: "Arrived")
        context.insert(memory)
        countdown.memories.append(memory)
        try context.save()

        let reader = ModelContext(container)
        let fetched = try XCTUnwrap(reader.fetch(FetchDescriptor<CountdownEvent>()).first)
        XCTAssertEqual(fetched.reminderOffsets, [0, 1, 7])
        XCTAssertEqual(fetched.memories.first?.text, "Arrived")
        reader.delete(fetched)
        try reader.save()
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<MemoryEntry>()), 0)
    }
}
