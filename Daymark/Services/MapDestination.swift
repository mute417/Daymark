import Foundation

enum MapDestination: String, CaseIterable {
    case apple = "Apple Maps", google = "Google Maps", waze = "Waze"

    func url(for location: String, directions: Bool) -> URL? {
        let key: String
        switch self {
        case .apple: key = "AppleMapsURL"
        case .google: key = "GoogleMapsURL"
        case .waze: key = "WazeURL"
        }
        guard let base = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              var parts = URLComponents(string: base), !location.isEmpty else { return nil }
        switch self {
        case .apple:
            parts.queryItems = [URLQueryItem(name: directions ? "daddr" : "q", value: location)]
        case .google:
            parts.path += directions ? "dir/" : "search/"
            parts.queryItems = [URLQueryItem(name: "api", value: "1"),
                                URLQueryItem(name: directions ? "destination" : "query", value: location)]
        case .waze:
            parts.queryItems = [URLQueryItem(name: "q", value: location)]
            if directions { parts.queryItems?.append(URLQueryItem(name: "navigate", value: "yes")) }
        }
        // A literal '+' is meaningful in Plus Codes and some addresses.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }
}
