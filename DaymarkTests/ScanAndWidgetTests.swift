import Foundation
import XCTest
@testable import Daymark

final class ScanAndWidgetTests: XCTestCase {
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testAutomaticMemoriesAtNextLocalDayIncludingDSTAndRecurrence() {
        let event = CountdownEvent(title: "Appointment", targetDate: date("2027-03-14T07:00:00Z"))
        event.timeZoneID = "America/New_York"
        XCTAssertFalse(event.isMemory(at: date("2027-03-15T03:59:59Z")))
        XCTAssertTrue(event.isMemory(at: date("2027-03-15T04:00:00Z")))
        event.allDay = false
        XCTAssertFalse(event.isMemory(at: date("2027-03-15T06:59:59Z")))
        XCTAssertTrue(event.isMemory(at: date("2027-03-15T07:00:00Z")))
        event.recurrence = "monthly"
        XCTAssertFalse(event.isMemory(at: date("2030-01-01T00:00:00Z")))
        XCTAssertFalse(event.allowsCelebration ?? false)
        event.isArchived = true
        XCTAssertTrue(event.isMemory(at: date("2030-01-01T00:00:00Z")))
    }

    func testStandaloneWidgetCopyKeepsTheScheduleWithoutPrivateData() throws {
        let event = CountdownEvent(title: "Trip | 東京", targetDate: date("2037-06-01T03:45:00Z"))
        event.allDay = false
        event.recurrence = "yearly"
        event.timeZoneID = "Asia/Tokyo"
        event.location = "Private address"
        event.notes = "Private notes"
        let text = try XCTUnwrap(WidgetSelection.text(for: event))
        XCTAssertFalse(text.contains("Private"))
        let copy = try XCTUnwrap(WidgetSelection.event(from: text))
        XCTAssertEqual(copy.targetDate, event.targetDate)
        XCTAssertEqual(copy.timeZoneID, event.timeZoneID)
        XCTAssertEqual(copy.recurrence, event.recurrence)
        XCTAssertEqual(copy.title, "Trip · 東京")
        event.isPrivate = true
        XCTAssertNil(WidgetSelection.text(for: event))
        XCTAssertNotNil(WidgetSelection.event(from: "2027-02-09 | Trip"))
        XCTAssertNil(WidgetSelection.event(from: "2027-02-31 | Invalid date"))
    }

    func testMailFolderSelectionUsesAllMailWithoutRepeatingLabels() throws {
        let rows = [
            #"* LIST (\HasNoChildren) "/" "INBOX""#,
            #"* LIST (\Noselect) "/" "[Gmail]""#,
            #"* LIST (\HasNoChildren) "/" "Archived trips""#
        ]
        XCTAssertEqual(MailFolder.selected(rows), ["INBOX", "Archived trips"])
        XCTAssertEqual(MailFolder.selected(rows + [#"* LIST (\HasNoChildren \All) "/" "[Gmail]/All Mail""#]),
                       ["[Gmail]/All Mail"])
        XCTAssertThrowsError(try MailboxReader.quoted("invalid\r\ntext"))
        XCTAssertEqual(try MailboxReader.quoted("Mail box"), "\"Mail box\"")
    }

    func testMailboxScanExtractsUpcomingDatesOnceAndOmitsDeliveryHeaders() async throws {
        let mail = """
        Date: Thu, 26 Dec 2035 04:05:00 GMT
        From: Test
        Subject: =?UTF-8?Q?Dentist_appointment?=
        Content-Type: text/plain

        Please attend on 2034-04-06 at 10:30 AM.
        """
        let text = try XCTUnwrap(IncomingText.emailForScan(Data(mail.utf8)))
        XCTAssertTrue(text.hasPrefix("Dentist appointment"))
        XCTAssertFalse(text.contains("2035"))
        var suggestions = DateRecommendations(now: date("2030-01-01T00:00:00Z"))
        try await suggestions.add(text: text)
        try await suggestions.add(text: text)
        try await suggestions.add(text: "Old trip\nJanuary 1, 2020")
        XCTAssertEqual(suggestions.items.count, 1)
        XCTAssertEqual(suggestions.items.first?.title, "Dentist appointment")
    }

    func testBatchOfNotesIsReviewedInDateOrder() async throws {
        let result = try await DateRecommendations.scan([
            "Renew passport\nJune 14, 2036", "Trip\nMay 22, 2035", "No dates",
            "Renew passport\nJune 14, 2036"
        ]) { _, _ in }
        XCTAssertEqual(result.messages, 4)
        XCTAssertEqual(result.suggestions.map(\.title), ["Trip", "Renew passport"])
    }
}
