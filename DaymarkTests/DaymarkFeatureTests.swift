import Foundation
import XCTest
import UniformTypeIdentifiers
@testable import Daymark

final class DaymarkFeatureTests: XCTestCase {
    func testLockAtLaunchOncePerProtectionCycle() throws {
        var session = LockSession(enabled: true)
        XCTAssertTrue(session.locked)
        XCTAssertTrue(session.promptPending)
        let first = try XCTUnwrap(session.begin())
        XCTAssertNil(session.begin())
        XCTAssertFalse(session.promptPending)
        XCTAssertTrue(session.finish(first, success: true, enable: true))
        XCTAssertFalse(session.locked)
        XCTAssertFalse(session.promptPending)
        session.deviceLocked()
        XCTAssertTrue(session.locked)
        let second = try XCTUnwrap(session.begin())
        session.deviceLocked()
        XCTAssertFalse(session.finish(second, success: true, enable: true))
        XCTAssertTrue(session.locked)
        let rejected = try XCTUnwrap(session.begin())
        XCTAssertTrue(session.finish(rejected, success: false, enable: true))
        XCTAssertTrue(session.locked)
        XCTAssertFalse(session.promptPending)
        let retry = try XCTUnwrap(session.begin())
        XCTAssertTrue(session.finish(retry, success: true, enable: true))
        XCTAssertFalse(session.locked)
    }

    func testToggleNeedsAuthenticationAndDisabledLockStaysOff() throws {
        var session = LockSession(enabled: false)
        session.deviceLocked()
        XCTAssertFalse(session.locked)
        let attempt = try XCTUnwrap(session.begin())
        session.finish(attempt, success: false, enable: true)
        XCTAssertFalse(session.enabled)
        let success = try XCTUnwrap(session.begin())
        session.finish(success, success: true, enable: true)
        XCTAssertTrue(session.enabled)
        XCTAssertFalse(session.locked)
        let failedDisable = try XCTUnwrap(session.begin())
        session.finish(failedDisable, success: false, enable: false)
        XCTAssertTrue(session.enabled)
    }

    func testGridUsesClockOfEventAndMarksEveryWeeklyOccurrence() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        calendar.firstWeekday = 2
        let noon = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-02-08T15:00:00Z"))
        let weekly = CountdownEvent(title: "Tuesday", targetDate: noon)
        weekly.timeZoneID = "Asia/Tokyo"
        weekly.recurrence = "weekly"
        let archived = CountdownEvent(title: "Archived", targetDate: noon)
        archived.isArchived = true
        let grid = CountdownMonth(containing: noon, calendar: calendar, events: [weekly, archived])
        XCTAssertEqual(grid.leadingSpaces, 0)
        XCTAssertEqual(grid.dayCount, 28)
        XCTAssertEqual(grid.byDay.keys.sorted(), [9, 16, 23])
        XCTAssertNil(grid.byDay[8])
        XCTAssertEqual(grid.byDay[9]?.first?.id, weekly.id)
        XCTAssertEqual(grid.byDay[16]?.first?.date, noon.addingTimeInterval(7 * 86400))
    }

    func testMonthlyGridClampsThe31stAndPreservesMonthEnd() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let anchor = try XCTUnwrap(ISO8601DateFormatter().date(from: "2028-01-31T03:30:00Z"))
        let event = CountdownEvent(title: "Repeat", targetDate: anchor)
        event.recurrence = "monthly"
        event.timeZoneID = "GMT"
        event.allDay = false
        let second = CountdownEvent(title: "Also", targetDate: anchor)
        second.timeZoneID = "GMT"
        second.recurrence = "monthly"
        for (distance, day) in [(12, 29), (41, 31)] {
            let grid = CountdownMonth(containing: anchor.addingTimeInterval(Double(distance) * 86400),
                                      calendar: calendar, events: [event, second])
            XCTAssertEqual(grid.byDay.keys.sorted(), [day])
            XCTAssertEqual(grid.byDay[day]?.count, 2)
        }
    }

    func testFrameClampsDragAndZoomWithoutExposingEdges() {
        let source = CGSize(width: 1600, height: 800)
        let frame = CGSize(width: 220, height: 200)
        let start = PhotoCrop()
        let maxCrop = start.adjusted(source: source, frame: frame, drag: CGSize(width: 9999, height: -9999), scale: 20)
        XCTAssertEqual(maxCrop.x, 0)
        XCTAssertEqual(maxCrop.y, 1)
        XCTAssertEqual(maxCrop.zoom, 6)
        let reset = maxCrop.adjusted(source: source, frame: frame, scale: 0.001)
        XCTAssertEqual(reset.zoom, 1)
        XCTAssertEqual(reset.imageSize(source, in: frame).height, frame.height)
        XCTAssertEqual(start.adjusted(source: source, frame: frame, scale: 2).x, 0.5, accuracy: 0.0001)
    }

    func testWidgetFeedOmitsPrivateAndArchivedDataAndRefreshes() throws {
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let event = CountdownEvent(title: "Trip", targetDate: .now)
        event.location = "Never put in the file"
        event.notes = "Private note"
        event.recurrence = "monthly"
        let hidden = CountdownEvent(title: "Sensitive", targetDate: .now)
        hidden.isPrivate = true
        let archived = CountdownEvent(title: "Old", targetDate: .now)
        archived.isArchived = true
        try WidgetFeed.publish([event, hidden, archived], enabled: true, to: url)
        let feed = try WidgetFeed.read(from: url)
        XCTAssertEqual(feed.items.count, 1)
        let copy = try XCTUnwrap(feed.items.first?.event())
        XCTAssertEqual(copy.id, event.id)
        XCTAssertEqual(copy.recurrence, "monthly")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(text.contains(event.notes))
        XCTAssertFalse(text.contains(event.location))
        XCTAssertFalse(text.contains(hidden.title))
        try WidgetFeed.publish([event], enabled: false, to: url)
        XCTAssertTrue(try WidgetFeed.read(from: url).items.isEmpty)
    }

    func testInboxRoundTripAndRemoval() throws {
        let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let inbox = ImportInbox(directory: dir)
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = try InboxItem(text: "Hotel booking\nFebruary 12, 2027")
        try inbox.save(item)
        XCTAssertEqual(try inbox.items(), [item])
        XCTAssertEqual(item.title, "Hotel booking")
        try inbox.remove(item.id)
        XCTAssertTrue(try inbox.items().isEmpty)
        XCTAssertThrowsError(try InboxItem(text: " \n "))
    }

    func testEmailAndNoteTextExtractionSkipsMailHeadersAndAttachments() throws {
        let input = """
        Date: 1 Jan 2001
        Content-Type: multipart/mixed; boundary="ABC"

        --ABC
        Content-Type: text/plain
        Content-Transfer-Encoding: quoted-printable

        Flight=20to=20Tokyo=20on=20February 9, 2027
        --ABC
        Content-Type: text/plain
        Content-Disposition: attachment

        Unwanted
        --ABC--
        """
        let value = try IncomingText.read(Data(input.utf8), type: .daymarkEmail)
        XCTAssertEqual(value, "Flight to Tokyo on February 9, 2027")
        let note = "Dinner on March 7, 2028"
        XCTAssertEqual(try IncomingText.read(Data(note.utf8), type: .plainText), note)
        let encoded = "Content-Type: text/plain\nContent-Transfer-Encoding: base64\n\n" + Data(note.utf8).base64EncodedString()
        XCTAssertEqual(try IncomingText.read(Data(encoded.utf8), type: .daymarkEmail), note)
    }
}
