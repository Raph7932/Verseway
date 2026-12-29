import SwiftUI
import MapKit
import CoreLocation
import Observation

extension Pin {
    init(_ point: MKMapPoint) { self.init(point.x, point.y) }
    init(_ coordinate: CLLocationCoordinate2D) { self.init(MKMapPoint(coordinate)) }
    var map: MKMapPoint { MKMapPoint(x: x, y: y) }
    var coordinate: CLLocationCoordinate2D { map.coordinate }
}

struct Place: Identifiable, Codable {
    var id = UUID()
    let title: String
    let address: String
    let point: Pin
    static var townHall: Place {
        Place(name: "Sydney Town Hall", address: "George Street, Sydney",
              point: Pin(CLLocationCoordinate2D(latitude: -33.87312, longitude: 151.20634)))
    }
    static var operaHouse: Place {
        Place(name: "Sydney Opera House", address: "Bennelong Point, Sydney",
              point: Pin(CLLocationCoordinate2D(latitude: -33.85709, longitude: 151.21526)))
    }
    init(_ item: MKMapItem) {
        title = item.name ?? "Destination"
        address = [item.placemark.thoroughfare, item.placemark.locality, item.placemark.administrativeArea]
            .compactMap { $0 }.filter { !$0.isEmpty && $0 != item.name }.joined(separator: ", ")
        point = Pin(item.placemark.coordinate)
    }
    init(name: String, address: String, point: Pin) {
        self.title = name; self.address = address; self.point = point
    }
    var item: MKMapItem {
        let value = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
        value.name = title
        return value
    }

    func named(_ name: String) -> Place {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = address.isEmpty ? title : address
        return Place(name: label.isEmpty ? title : label, address: details, point: point)
    }

    var icon: String {
        switch title.lowercased() {
        case "home": return "house.fill"
        case "work": return "briefcase.fill"
        default: return "mappin.and.ellipse"
        }
    }
}

enum LiveError: LocalizedError {
    case noPosition, noRoute, denied, stale
    var errorDescription: String? {
        switch self {
        case .noPosition: return "No recent GPS fix yet. Try again near a window or outdoors."
        case .noRoute: return "Maps couldn’t find a driving route here. Try another destination."
        case .denied: return "Location is off. Allow location while using Verseway in Settings, or try the London demo."
        case .stale: return "Waiting for an accurate location. Check that Precise Location is available."
        }
    }
}

@MainActor @Observable
final class LiveTravel: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var search: MKLocalSearch?
    private var directions: MKDirections?
    private let geocoder = CLGeocoder()
    private var geocodeStarted = Date.distantPast
    private var roadAnchor: CLLocation?
    private var lookupGeneration = UUID()
    var location: CLLocation?
    var issue: String?
    var requested = false
    var roadName: String?
    @ObservationIgnored var onLocation: ((CLLocation) -> Void)?
    @ObservationIgnored var onDenied: (() -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = kCLDistanceFilterNone
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }
    var recent: CLLocation? {
        guard let location, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 100,
              abs(location.timestamp.timeIntervalSinceNow) < 20 else { return nil }
        return location
    }

    func request() {
        requested = true
        issue = nil
        switch status {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.startUpdatingLocation()
        default: issue = LiveError.denied.localizedDescription
        }
    }

    func stop() {
        requested = false
        manager.stopUpdatingLocation()
        stopSearch()
        cancelRoute()
        clearGeocode()
        location = nil
        issue = nil
    }
    func clearGeocode() {
        geocoder.cancelGeocode()
        lookupGeneration = UUID()
        roadName = nil
        roadAnchor = nil
        geocodeStarted = .distantPast
    }
    func stopSearch() { search?.cancel(); search = nil }
    func cancelRoute() { directions?.cancel(); directions = nil }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self, self.requested else { return }
            switch self.status {
            case .authorizedAlways, .authorizedWhenInUse: self.request()
            case .denied, .restricted:
                self.manager.stopUpdatingLocation()
                self.location = nil
                self.issue = LiveError.denied.localizedDescription
                self.onDenied?()
            default: break
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.requested else { return }
            if (error as? CLError)?.code == .locationUnknown { return }
            self.issue = (error as? CLError)?.code == .denied ? LiveError.denied.localizedDescription :
                LiveError.noPosition.localizedDescription
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        Task { @MainActor [weak self] in
            guard let self, self.requested, fix.horizontalAccuracy >= 0, abs(fix.timestamp.timeIntervalSinceNow) < 20 else { return }
            if let previous = self.location, previous.timestamp >= fix.timestamp { return }
            self.location = fix
            self.issue = fix.horizontalAccuracy >= 100 ? LiveError.stale.localizedDescription : nil
            self.onLocation?(fix)
        }
    }

    /// Resolve a street explicitly for opted-in history. Never infer a street from a stale fix.
    func updateStreet(_ fix: CLLocation) {
        if let roadAnchor, fix.distance(from: roadAnchor) > 190 { roadName = nil }
        guard !geocoder.isGeocoding, Date().timeIntervalSince(geocodeStarted) >= 60,
              roadAnchor.map({ $0.distance(from: fix) > 80 }) ?? true else { return }
        geocodeStarted = Date()
        let generation = lookupGeneration
        geocoder.reverseGeocodeLocation(fix) { [weak self] results, _ in
            Task { @MainActor in
                guard let self, self.lookupGeneration == generation,
                      let street = results?.first?.thoroughfare, let here = self.location,
                      here.distance(from: fix) <= 190 else { return }
                self.roadName = street
                self.roadAnchor = fix
            }
        }
    }

    func find(_ text: String, near origin: Place? = nil) async throws -> [Place] {
        stopSearch()
        let query = MKLocalSearch.Request()
        query.naturalLanguageQuery = text
        query.resultTypes = [.pointOfInterest, .address]
        if let here = origin?.point.coordinate ?? recent?.coordinate {
            query.region = MKCoordinateRegion(center: here, latitudinalMeters: 46000, longitudinalMeters: 46000)
        }
        let task = MKLocalSearch(request: query)
        search = task
        let result = try await task.start()
        try Task.checkCancellation()
        guard task === search else { throw CancellationError() }
        return Array(result.mapItems.prefix(20)).map(Place.init)
    }

    func routes(to place: Place, from origin: Place? = nil) async throws -> [Journey] {
        guard let here = origin?.point.coordinate ?? recent?.coordinate else { throw LiveError.noPosition }
        cancelRoute()
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: here))
        request.destination = place.item
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        let task = MKDirections(request: request)
        directions = task
        let response = try await task.calculate()
        try Task.checkCancellation()
        guard task === directions else { throw CancellationError() }
        let usable = response.routes.filter {
            $0.polyline.pointCount > 1 && $0.distance > 1 && $0.expectedTravelTime > 0
        }.sorted { $0.expectedTravelTime < $1.expectedTravelTime }
        guard !usable.isEmpty else { throw LiveError.noRoute }
        return usable.prefix(3).enumerated().map { i, route in
            let label = i == 0 ? "fastest" : (route.name.isEmpty ? "alternate" : route.name)
            return Self.convert(route, to: place, label: label, previewOrigin: origin?.title)
        }
    }

    /// MapKit provides route-wide time. Allocate time by step length, preserving the route total.
    private static func convert(_ route: MKRoute, to place: Place, label: String, previewOrigin: String?) -> Journey {
        func points(_ line: MKPolyline) -> [Pin] {
            let p = line.points()
            return (0..<line.pointCount).map { Pin(p[$0]) }
        }
        let steps = route.steps.filter { $0.distance > 0 && $0.polyline.pointCount > 1 }
        let total = steps.reduce(0) { $0 + $1.distance }
        var legs: [Leg] = []
        for (i, step) in steps.enumerated() {
            let isFinal = i == steps.count - 1
            let next = isFinal ? "Arrive at \(place.title)" : steps[i + 1].instructions
            let instruction = next.isEmpty ? "Continue on the route" : next
            let maneuver = isFinal ? Maneuver.finish : Maneuver.from(instruction: instruction)
            let road = step.instructions.isEmpty ? route.name : step.instructions
            legs.append(Leg(street: road, points: points(step.polyline),
                            seconds: route.expectedTravelTime * step.distance / max(1, total),
                            move: maneuver, next: instruction, instruction: instruction))
        }
        if legs.isEmpty {
            legs = [Leg(street: route.name, points: points(route.polyline), seconds: route.expectedTravelTime,
                        move: .finish, next: place.title, instruction: "Continue to \(place.title)")]
        }
        return Journey(id: UUID().uuidString, title: place.title, address: place.address, label: label,
                       metres: route.distance, legs: legs, previewOrigin: previewOrigin)
    }

    func openDirections(_ place: Place) {
        place.item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
