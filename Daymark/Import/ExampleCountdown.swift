#if DEBUG
import SwiftUI

enum ExampleCountdown {
    static func japanTrip() -> CountdownEvent {
        let calendar = CountdownEvent.calendar(system: "gregorian", timeZoneID: "Asia/Tokyo")
        let start = calendar.startOfDay(for: Date())
        let date = calendar.date(byAdding: .day, value: 42, to: start) ?? start
        let trip = CountdownEvent(title: "Japan Autumn Trip", targetDate: date)
        trip.timeZoneID = calendar.timeZone.identifier
        trip.shortLabel = "Japan Trip"
        trip.place = EventPlace(name: "Tokyo Station", point: MapPoint(latitude: 35.681236, longitude: 139.767125),
                                address: "1 Chome Marunouchi, Chiyoda City, Tokyo 100-0005, Japan")
        if let cover = UIImage(named: "AutumnTrip")?.jpegData(compressionQuality: 0.88) {
            trip.backgroundMode = "photo"
            trip.photoData = cover
            trip.photoFocalX = 0.95
            trip.photoFocalY = 0.22
        }
        return trip
    }
}
#endif
