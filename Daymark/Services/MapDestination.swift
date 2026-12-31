import Foundation
import CoreLocation

struct MapPoint: Equatable, Hashable, Sendable {
    let latitude: Double
    let longitude: Double

    init?(latitude: Double?, longitude: Double?) {
        guard let latitude, let longitude,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    init?(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var coordinates: String {
        String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
    }
}

struct EventPlace: Equatable, Sendable {
    let name: String
    let point: MapPoint?

    let address: String?

    init(name: String, point: MapPoint? = nil, address: String? = nil) {
        let full = address?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.address = full?.isEmpty == false ? full : nil
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? (self.address ?? point?.coordinates ?? "") : trimmed
        self.point = point
    }
}

extension CountdownEvent {
    var place: EventPlace {
        get { EventPlace(name: location, point: MapPoint(latitude: latitude, longitude: longitude), address: locationAddress) }
        set {
            location = newValue.name
            locationAddress = newValue.address
            latitude = newValue.point?.latitude
            longitude = newValue.point?.longitude
        }
    }
}

enum MapDestination: String, CaseIterable {
    case apple = "Apple Maps", google = "Google Maps", waze = "Waze"

    func url(for location: String, directions: Bool) -> URL? {
        url(for: EventPlace(name: location), directions: directions)
    }

    func url(for place: EventPlace, directions: Bool) -> URL? {
        let key: String
        switch self {
        case .apple: key = "AppleMapsURL"
        case .google: key = "GoogleMapsURL"
        case .waze: key = "WazeURL"
        }
        guard let base = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              var parts = URLComponents(string: base), !place.name.isEmpty else { return nil }
        let coordinates = place.point?.coordinates
        let destination = coordinates ?? place.name
        switch self {
        case .apple:
            if !directions, let coordinates {
                parts.queryItems = [URLQueryItem(name: "ll", value: coordinates),
                                    URLQueryItem(name: "q", value: place.name)]
            } else {
                parts.queryItems = [URLQueryItem(name: directions ? "daddr" : "q", value: destination)]
            }
        case .google:
            parts.path += directions ? "dir/" : "search/"
            parts.queryItems = [URLQueryItem(name: "api", value: "1"),
                                URLQueryItem(name: directions ? "destination" : "query", value: destination)]
        case .waze:
            parts.queryItems = [URLQueryItem(name: coordinates == nil ? "q" : "ll", value: destination)]
            if directions { parts.queryItems?.append(URLQueryItem(name: "navigate", value: "yes")) }
            else if coordinates != nil { parts.queryItems?.append(URLQueryItem(name: "z", value: "16")) }
        }
        // A literal '+' is meaningful in Plus Codes and some addresses.
        parts.percentEncodedQuery = parts.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
            .replacingOccurrences(of: ",", with: "%2C")
        return parts.url
    }
}
