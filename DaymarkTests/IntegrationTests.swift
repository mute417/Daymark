import Foundation
import SwiftData
import XCTest
@testable import Daymark

final class IntegrationTests: XCTestCase {
    func testExactPinWinsOverLabelForAllViewAndNavigationLinks() throws {
        let point = try XCTUnwrap(MapPoint(latitude: -33.867486, longitude: 151.20699))
        let place = EventPlace(name: "Meet here + ☕️", point: point)
        XCTAssertEqual(point.coordinates, "-33.867486,151.206990")
        for service in MapDestination.allCases {
            for directions in [false, true] {
                let url = try XCTUnwrap(service.url(for: place, directions: directions))
                let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
                let items = try XCTUnwrap(parts.queryItems)
                let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
                switch service {
                case .apple:
                    XCTAssertEqual(values[directions ? "daddr" : "ll"], point.coordinates)
                    if !directions { XCTAssertEqual(values["q"], place.name) }
                case .google:
                    XCTAssertEqual(values[directions ? "destination" : "query"], point.coordinates)
                    XCTAssertTrue(url.absoluteString.contains("%2C"))
                case .waze:
                    XCTAssertEqual(values["ll"], point.coordinates)
                    XCTAssertEqual(values["navigate"], directions ? "yes" : nil)
                    XCTAssertNil(values["q"])
                }
            }
        }
    }

    func testPinValidationAndClearing() throws {
        XCTAssertNil(MapPoint(latitude: 91, longitude: 20))
        XCTAssertNil(MapPoint(latitude: nil, longitude: 20))
        XCTAssertNil(MapPoint(latitude: 30, longitude: -181))
        XCTAssertNil(MapPoint(latitude: .nan, longitude: 0))
        let origin = try XCTUnwrap(MapPoint(latitude: 0, longitude: 0))
        let event = CountdownEvent(title: "Pin", targetDate: .now)
        event.place = EventPlace(name: "", point: origin)
        XCTAssertEqual(event.location, "0.000000,0.000000")
        event.place = EventPlace(name: " New address ")
        XCTAssertEqual(event.location, "New address")
        XCTAssertNil(event.latitude)
        XCTAssertNil(event.longitude)
        XCTAssertNil(event.place.point)
    }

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
