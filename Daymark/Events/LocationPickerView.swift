import CoreLocation
import Contacts
import MapKit
import SwiftUI

extension MapPoint {
    var neighborhood: MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate, latitudinalMeters: 1_200, longitudinalMeters: 1_200)
    }
}

private struct SearchPlace: Identifiable {
    let id = UUID()
    let name: String
    let address: String
    let point: MapPoint

    #if DEBUG
    init(name: String, address: String, point: MapPoint) {
        self.name = name
        self.address = address
        self.point = point
    }
    #endif

    init?(_ item: MKMapItem) {
        let coordinate: CLLocationCoordinate2D
        if #available(iOS 26.0, *) {
            coordinate = item.location.coordinate
            address = item.address?.fullAddress ?? ""
        } else {
            coordinate = item.placemark.coordinate
            address = item.placemark.title ?? ""
        }
        guard let point = MapPoint(coordinate) else { return nil }
        self.point = point
        name = item.name ?? (address.isEmpty ? point.coordinates : address)
    }
}

struct LocationPickerView: View {
    let select: (EventPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var heightClass
    @StateObject private var locator = PinLocator()
    @State private var camera: MapCameraPosition
    @State private var viewport: MKCoordinateRegion?
    @State private var pin: MapPoint?
    @State private var name: String
    @State private var address: String
    @State private var query: String
    @State private var enteringQuery: Bool
    @State private var results: [SearchPlace] = []
    @State private var searching = false
    @State private var message: String?
    @State private var lookupID: UUID?
    @FocusState private var focus: Field?
    private enum Field { case search, label }

    init(place: EventPlace, select: @escaping (EventPlace) -> Void) {
        self.select = select
        _camera = State(initialValue: place.point.map { .region($0.neighborhood) } ?? .automatic)
        _pin = State(initialValue: place.point)
        _name = State(initialValue: place.name)
        let display = place.address ?? place.name
        _address = State(initialValue: display)
        _query = State(initialValue: place.point == nil ? display : "")
        _enteringQuery = State(initialValue: place.point == nil && !display.isEmpty)
        if place.point != nil && (place.address == nil || display == place.point?.coordinates) { _lookupID = State(initialValue: UUID()) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                map
                    .overlay(alignment: .top) {
                        if enteringQuery && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            searchResults
                        }
                    }
                if focus != .search { selectionPanel }
            }
            .navigationTitle("Choose Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Pin") {
                        guard let pin else { return }
                        select(EventPlace(name: name, point: pin, address: address == pin.coordinates ? nil : address))
                        dismiss()
                    }
                    .disabled(pin == nil || enteringQuery)
                    .accessibilityIdentifier("map.save")
                }
            }
            .task(id: enteringQuery ? query : "") { await search() }
            .task(id: lookupID) { await loadAddress() }
            .onChange(of: locator.result) { _, value in
                if let value { dropPin(value, recenter: true) }
            }
            .alert("Location unavailable", isPresented: Binding(
                get: { locator.error != nil }, set: { if !$0 { locator.error = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(locator.error ?? "") }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            if enteringQuery || pin == nil {
                TextField("Search for a place or address", text: $query)
                    .focused($focus, equals: .search)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { focus = nil }
                    .onChange(of: query) { _, text in
                        if !text.isEmpty && pin == nil { enteringQuery = true }
                    }
                    .accessibilityLabel("Search for a place or address")
                    .accessibilityIdentifier("map.search")
            } else {
                Button {
                    lookupID = nil
                    query = ""
                    enteringQuery = true
                    Task { @MainActor in focus = .search }
                } label: {
                    Text(address)
                        .foregroundStyle(.primary).multilineTextAlignment(.leading)
                        .lineLimit(5).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map.address")
                .accessibilityHint("Search for a different address")
            }
            if searching { ProgressView().controlSize(.small) }
            if enteringQuery && !query.isEmpty {
                Button {
                    lookupID = nil
                    enteringQuery = true
                    query = ""
                    focus = .search
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 36)
                }
                .accessibilityLabel("Clear search")
            }
            if enteringQuery && pin != nil {
                Button("Undo") { clearSearch() }.font(.subheadline)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 3)
        .frame(minHeight: 44)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if let pin {
                    Marker(name.isEmpty ? "Dropped Pin" : name, coordinate: pin.coordinate).tint(.red)
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .mapControls { MapCompass(); MapScaleView() }
            .onMapCameraChange { viewport = $0.region }
            .onTapGesture { position in
                guard results.isEmpty, let coordinate = proxy.convert(position, from: .local), let point = MapPoint(coordinate) else { return }
                dropPin(point, recenter: false)
            }
            .accessibilityIdentifier("map.canvas")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var searchResults: some View {
        if let message {
            VStack(spacing: 6) {
                Text(message)
                .font(.subheadline)
                Button("Use address without a pin") {
                    select(EventPlace(name: query))
                    dismiss()
                }
            }
            .padding().frame(maxWidth: .infinity)
            .background(.regularMaterial)
        } else if !results.isEmpty {
            GeometryReader { bounds in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { result in
                            Button {
                                choose(result)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "mappin.circle.fill").foregroundStyle(.red).font(.title2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(result.name).font(.headline)
                                        if !result.address.isEmpty && result.address != result.name {
                                            Text(result.address).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                }
                                .multilineTextAlignment(.leading)
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("map.result")
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: min(bounds.size.height, CGFloat(results.count) * 80, 292))
                .background(.regularMaterial)
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var selectionPanel: some View {
        VStack(spacing: 10) {
            if let pin {
                HStack(spacing: 9) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(.red).font(.title2)
                    VStack(alignment: .leading, spacing: 3) {
                        TextField("Pin name", text: $name)
                            .focused($focus, equals: .label)
                            .font(.headline)
                            .onSubmit { focus = nil }
                        Text(pin.coordinates).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .accessibilityIdentifier("map.coordinates")
                    }
                    if lookupID != nil { ProgressView().controlSize(.small) }
                }
            } else if heightClass != .compact {
                Text("Tap the map to drop a pin, or search above.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if focus != .label {
                HStack(spacing: 10) {
                    Button {
                        if let center = viewport?.center, let point = MapPoint(center) {
                            dropPin(point, recenter: false)
                        }
                    } label: {
                        Label("Pin Center", systemImage: "scope")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .accessibilityIdentifier("map.center")
                    .disabled(viewport == nil)
                    Button {
                        clearSearch()
                        locator.request()
                    } label: {
                        if locator.fetching {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 32)
                        } else {
                            Label("My Location", systemImage: "location.fill")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                    }
                    .disabled(locator.fetching)
                }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: 640)
    }

    private func choose(_ place: SearchPlace) {
        // Remove the search field before changing the camera. Resigning a
        // text field can emit a final edit that used to disable Use Pin.
        lookupID = nil
        locator.cancel()
        pin = place.point
        name = place.name
        address = place.address.isEmpty ? place.name : place.address
        clearSearch()
        camera = .region(place.point.neighborhood)
        if place.address.isEmpty { lookupID = UUID() }
    }

    private func clearSearch() {
        focus = nil
        enteringQuery = false
        query = ""
        searching = false
        results = []
        message = nil
    }

    private func dropPin(_ point: MapPoint, recenter: Bool) {
        clearSearch()
        locator.cancel()
        pin = point
        name = ""
        address = point.coordinates
        lookupID = UUID()
        if recenter { camera = .region(point.neighborhood) }
    }

    private func search() async {
        let input = enteringQuery ? query.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        results = []
        message = nil
        searching = !input.isEmpty
        guard !input.isEmpty else { return }
        defer { if !Task.isCancelled { searching = false } }
        do {
            try await Task.sleep(for: .milliseconds(375))
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-daymarkUITest"),
               input.lowercased() == "uenopark",
               let point = MapPoint(latitude: 35.7148, longitude: 139.774) {
                results = [SearchPlace(name: "Ueno Park", address: "Uenokoen, Taito City, Tokyo, Japan", point: point)]
                return
            }
            #endif
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = input
            if let viewport, viewport.span.longitudeDelta < 100 { request.region = viewport }
            let response = try await MKLocalSearch(request: request).start()
            try Task.checkCancellation()
            guard enteringQuery else { return }
            results = response.mapItems.prefix(10).compactMap { SearchPlace($0) }
            if results.isEmpty { message = "No places found. Try a different search or drop a pin." }
        } catch {
            if !Task.isCancelled && enteringQuery { message = "Couldn’t find a place. Try another search or tap the map." }
        }
    }

    // Keep the original coordinate even if the geocoder suggests a nearby
    // street. Offline users can still name a pin or save its coordinates.
    private func loadAddress() async {
        guard let id = lookupID, let pin else { return }
        let location = CLLocation(latitude: pin.latitude, longitude: pin.longitude)
        let label: String?
        let full: String?
        if #available(iOS 26.0, *) {
            let request = MKReverseGeocodingRequest(location: location)
            let item = try? await request?.mapItems.first
            full = item?.address?.fullAddress
            label = item?.name ?? full
        } else {
            let item = try? await CLGeocoder().reverseGeocodeLocation(location).first
            full = item?.postalAddress.map {
                CNPostalAddressFormatter.string(from: $0, style: .mailingAddress)
                    .components(separatedBy: .newlines).joined(separator: ", ")
            }
            label = item?.name ?? item?.locality
        }
        guard !Task.isCancelled, lookupID == id else { return }
        if name.isEmpty && focus != .label { name = label ?? "" }
        if let value = full ?? label, !value.isEmpty, !enteringQuery {
            address = value
        }
        lookupID = nil
    }
}

/// A single position fix, only after a deliberate tap on My Location.
@MainActor
private final class PinLocator: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var result: MapPoint?
    @Published private(set) var fetching = false
    @Published var error: String?
    private lazy var manager: CLLocationManager = {
        let value = CLLocationManager()
        value.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        value.delegate = self
        return value
    }()

    func request() {
        result = nil
        fetching = true
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            locateIfAllowed()
        }
    }

    func cancel() {
        if fetching { manager.stopUpdatingLocation() }
        fetching = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if fetching { locateIfAllowed() }
    }

    private func locateIfAllowed() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .notDetermined: break
        default:
            fetching = false
            error = "Allow location access in Settings, or choose a place by searching or tapping the map."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard fetching else { return }
        fetching = false
        result = locations.last.flatMap { MapPoint($0.coordinate) }
        if result == nil { error = "No position found. You can still select a pin on the map." }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard fetching else { return }
        fetching = false
        self.error = "Couldn’t find your position. Try again or choose a place on the map."
    }
}
