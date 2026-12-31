import SwiftData
import XCTest
@testable import Daymark

final class ImportTests: XCTestCase {
    @MainActor
    func testCalendarSnapshotPreservesTextAndLocalDates() async throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-02-08T15:00:00Z"))
        let trip = CountdownEvent(title: "Tokyo, Japan; " + String(repeating: "東京🗼", count: 12), targetDate: start)
        trip.notes = "Line one\nSUMMARY:Line two\\n"
        trip.timeZoneID = tokyo.identifier
        trip.place = EventPlace(name: "Tokyo Station, Exit 2", point: MapPoint(latitude: 35.681236, longitude: 139.767125))
        let flight = CountdownEvent(title: "Departure", targetDate: start)
        flight.allDay = false
        let output = CalendarFile(events: [trip, flight], now: start).contents()
        XCTAssertTrue(output.contains("DTSTART;VALUE=DATE:20270209\r\n"))
        XCTAssertTrue(output.contains("DTSTART:20270208T150000Z\r\n"))
        XCTAssertTrue(output.contains("GEO:35.681236;139.767125\r\n"))
        XCTAssertTrue(output.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
        let parsed = CalendarFile.parse(output, localZone: tokyo)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed.first?.title, trip.title)
        XCTAssertEqual(parsed.first?.location, trip.location)
        XCTAssertEqual(parsed.first?.point, trip.place.point)
        XCTAssertEqual(parsed.first?.notes, trip.notes)
        XCTAssertEqual(parsed.first?.date, start)
        XCTAssertEqual(parsed.last?.date, start)
        XCTAssertEqual(parsed.last?.allDay, false)
    }

    func testCalendarSkipsCanceledEventsAndNestedAlarms() throws {
        let input = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        DTSTART;TZID=Asia/Tokyo:20270209T093000
        SUMMARY:Meeting
        RRULE:FREQ=WEEKLY
        DESCRIPTION:Plan
        BEGIN:VALARM
        DESCRIPTION:Not the notes
        END:VALARM
        END:VEVENT
        BEGIN:VEVENT
        DTSTART:20270210T080000Z
        STATUS:CANCELLED
        END:VEVENT
        END:VCALENDAR
        """
        let parsed = CalendarFile.parse(input)
        XCTAssertEqual(parsed.count, 1)
        let item = try XCTUnwrap(parsed.first)
        XCTAssertEqual(item.notes, "Plan")
        XCTAssertEqual(item.recurrence, "weekly")
        XCTAssertEqual(item.date, ISO8601DateFormatter().date(from: "2027-02-09T00:30:00Z"))
    }

    @MainActor
    func testRestoreKeepsLocalEditsAndPrivateEventsLocked() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: CountdownEvent.self, MemoryEntry.self, configurations: config)
        let context = container.mainContext
        let existing = CountdownEvent(title: "Original", targetDate: .now)
        existing.isPinned = true
        context.insert(existing)
        let trip = CountdownEvent(title: "Trip", targetDate: .now)
        trip.memories = [MemoryEntry(date: .now, text: "Booked flights")]
        trip.memories.first?.photoData = Data([2, 4, 6])
        trip.memories.first?.videoData = Data([3, 5, 7])
        trip.memories.first?.videoExtension = "mp4"
        trip.memories.first?.videoPoster = Data([9, 9])
        trip.photoZoom = 2.25
        trip.isPrivate = true
        trip.isPinned = true
        trip.reminderOffsets = [0, 1, 7]
        trip.photoData = Data([1, 2, 3])
        trip.place = EventPlace(name: "Entrance", point: MapPoint(latitude: 40.712, longitude: -74.006), address: "Park Row, New York, NY")
        let reserved = CountdownEvent(title: "Already unlocked", targetDate: .now)
        let shared = CountdownEvent(title: "Shared", targetDate: .now)
        shared.isShared = true
        shared.sharedOwner = "owner"
        let backup = DaymarkBackup(events: [existing, trip, trip, reserved, shared])
        existing.title = "New title"
        try context.save()

        let decoded = try DaymarkBackup.decode(backup.encoded())
        let restored = try decoded.restore(in: context, excluding: [reserved.id])
        XCTAssertEqual(restored, 2)
        let repeated = try decoded.restore(in: context, excluding: [reserved.id])
        XCTAssertEqual(repeated, 0)
        let results = try context.fetch(FetchDescriptor<CountdownEvent>(sortBy: [SortDescriptor(\.targetDate)]))
        XCTAssertEqual(results.count, 3)
        XCTAssertEqual(existing.title, "New title")
        let copy = try XCTUnwrap(results.first { $0.id == trip.id })
        XCTAssertTrue(copy.isPrivate)
        XCTAssertFalse(copy.isPinned)
        XCTAssertEqual(copy.memories.first?.text, "Booked flights")
        XCTAssertEqual(copy.photoData, trip.photoData)
        XCTAssertEqual(copy.photoZoom, trip.photoZoom)
        XCTAssertEqual(copy.memories.first?.photoData, Data([2, 4, 6]))
        XCTAssertEqual(copy.memories.first?.videoData, Data([3, 5, 7]))
        XCTAssertEqual(copy.memories.first?.videoExtension, "mp4")
        XCTAssertEqual(copy.memories.first?.videoPoster, Data([9, 9]))
        XCTAssertEqual(MemoryMedia.all(for: copy).count, 3)
        XCTAssertEqual(MemoryMedia.fileExtension("../../invalid"), "mov")
        XCTAssertEqual(copy.place, trip.place)
        XCTAssertEqual(copy.reminderOffsets, [0, 1, 7])
        let local = try XCTUnwrap(results.first { $0.id == shared.id })
        XCTAssertNil(local.sharedOwner)
        XCTAssertFalse(local.isShared)
    }

    func testRejectsUnknownBackupVersion() {
        XCTAssertThrowsError(try DaymarkBackup.decode(Data(#"{"version":99,"records":[]}"#.utf8)))
    }
}
