import Foundation
import SwiftData
import XCTest
@testable import Daymark

final class IntegrationTests: XCTestCase {
    func testEveryMapURLRoundTripsAnInternationalAddress() throws {
        let address = "7Q9W+5J 東京 & Café #3? North, 5/F"
        for service in MapDestination.allCases {
            XCTAssertNil(service.url(for: "", directions: false))
            for directions in [true, false] {
                let url = try XCTUnwrap(service.url(for: address, directions: directions))
                let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
                XCTAssertEqual(parts.scheme, "https")
                XCTAssertNil(parts.fragment)
                XCTAssertTrue(url.absoluteString.contains("%2B"))
                let items = try XCTUnwrap(parts.queryItems)
                let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
                switch service {
                case .apple:
                    XCTAssertEqual(parts.host, "maps.apple.com")
                    XCTAssertEqual(values[directions ? "daddr" : "q"], address)
                case .google:
                    XCTAssertEqual(parts.host, "www.google.com")
                    XCTAssertEqual(parts.path, directions ? "/maps/dir/" : "/maps/search/")
                    XCTAssertEqual(values[directions ? "destination" : "query"], address)
                case .waze:
                    XCTAssertEqual(parts.host, "waze.com")
                    XCTAssertEqual(values["q"], address)
                    XCTAssertEqual(values["navigate"], directions ? "yes" : nil)
                }
            }
        }
    }

    func testExampleIsAnUncommittedDraftUsingItsOwnTimeZone() throws {
        let event = ExampleCountdown.japanTrip()
        XCTAssertNil(event.modelContext)
        XCTAssertEqual(event.title, "Japan Autumn Trip")
        XCTAssertEqual(event.location, "Tokyo Station")
        XCTAssertEqual(event.daysRemaining(at: Date()), 42)
        XCTAssertEqual(event.timeZoneID, "Asia/Tokyo")
        XCTAssertEqual(event.backgroundMode, "photo")
        XCTAssertFalse(try XCTUnwrap(event.photoData).isEmpty)
        XCTAssertFalse(event.notificationsEnabled)
        XCTAssertFalse(event.isShared)
    }

    func testMultipleActiveTimeZonesNeverRevealPrivateOrArchivedEvents() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let events = ["America/New_York", "Europe/London", "Asia/Tokyo", "Pacific/Auckland"].map { zone in
            let item = CountdownEvent(title: zone, targetDate: now.addingTimeInterval(172_800))
            item.timeZoneID = zone
            return item
        }
        events[0].isPrivate = true
        events[1].isArchived = true
        let agenda = DaymarkStore.publicAgenda(events, at: now)
        XCTAssertEqual(Set(agenda.map(\.id)), Set(events.suffix(2).map(\.id)))
        let dates = agenda.map { $0.occurrence(at: now) }
        XCTAssertEqual(dates, dates.sorted())
    }
}
