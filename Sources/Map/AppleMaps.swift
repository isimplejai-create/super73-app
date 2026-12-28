import MapKit
import Network
import UIKit

/// Everything the app asks Apple's maps for beside the ground itself: a way to a place, a search, and to open that place in Apple
/// Maps. Only the two ends of the way, or the words of the search and the region around the bike, go out. The path of a ride never
/// does, and nothing of this is written to the log. Main thread only.
final class AppleMaps {
    /// The name for it came with a later Xcode. The value is in iOS since 14.
    private static let cycling = MKDirectionsTransportType(rawValue: 1 << 3)

    private let network = NWPathMonitor()
    /// Until iOS has said something, a question is worth a try.
    private var hasNetwork = true
    var onNetworkBack: () -> Void = {}
    private var directions: MKDirections?
    private var search: MKLocalSearch?

    init() {
        network.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let had = self.hasNetwork
            self.hasNetwork = path.status == .satisfied
            if self.hasNetwork && !had { self.onNetworkBack() }
        }
        network.start(queue: .main)
    }

    // MARK: A way

    /// The answer comes later, on the main thread. A new question ends the one before.
    func route(_ ask: WayThere.Ask, answer: @escaping (WayThere.Answer) -> Void) {
        directions?.cancel()
        guard hasNetwork else { return DispatchQueue.main.async { answer(.noSignal) } }
        let request = MKDirections.Request()
        // Plain places at both ends. "The current location" would start MapKit's own reader of GPS.
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(ask.from)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(ask.to)))
        request.transportType = ask.kind == .bike ? Self.cycling : .automobile
        request.highwayPreference = .avoid
        let one = MKDirections(request: request)
        directions = one
        one.calculate { [weak self] response, error in
            answer(self?.read(response?.routes, error, ask.kind) ?? .noAnswer)
        }
    }

    private func read(_ routes: [MKRoute]?, _ error: Error?, _ kind: WayThere.Kind) -> WayThere.Answer {
        if let error { return Self.isOffline(error) || !hasNetwork ? .noSignal : Self.isNothing(error) ? .nothing : .noAnswer }
        guard let routes, !routes.isEmpty else { return .nothing }
        // A bike route says of itself that it is for cars (type 1, iOS 18), although it goes over bike paths. So what it is follows from
        // what was asked for: where Apple has no bike routes, it answered with an error (Sources/Scene/RouteCheck.swift).
        // A highway is refused for both.
        guard let route = WayThere.usable(routes, hasHighways: { $0.hasHighways }) else { return .highway }
        let steps = RouteSteps.places(route.steps.map { (words: $0.instructions, line: Self.spots($0.polyline)) })
        return .found(.init(kind: kind, steps: steps, line: Self.spots(route.polyline)))
    }

    static func spots(_ line: MKPolyline) -> [Spot] {
        let points = line.points()
        return (0..<line.pointCount).map { Spot(points[$0].coordinate) }
    }

    // MARK: A search

    func find(_ words: String, near spot: Spot, answer: @escaping (PlaceSearch.Answer) -> Void) {
        search?.cancel()
        guard hasNetwork else { return DispatchQueue.main.async { answer(.noSignal) } }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = words
        // As far as the bike goes and comes back.
        request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(spot), latitudinalMeters: 30_000, longitudinalMeters: 30_000)
        let one = MKLocalSearch(request: request)
        search = one
        one.start { [weak self] response, error in
            if let error { return answer(Self.isOffline(error) || self?.hasNetwork == false ? .noSignal : Self.isNothing(error) ? .found([]) : .noAnswer) }
            answer(.found((response?.mapItems ?? []).map { item in
                let place = item.placemark, street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
                let address = [street, place.locality ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
                return Destination(name: item.name, address: address.isEmpty ? nil : address, spot: Spot(place.coordinate))
            }))
        }
    }

    /// Nobody waits for the answers any more.
    func stopAsking() {
        directions?.cancel()
        search?.cancel()
        (directions, search) = (nil, nil)
    }

    // MARK: Apple Maps

    /// With the way there, by whatever the person uses in Apple Maps.
    func open(_ place: Destination) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(place.spot)))
        item.name = place.title
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }

    // MARK: Errors

    private static func isNothing(_ error: Error) -> Bool {
        let code = (error as? MKError)?.code
        return code == .directionsNotFound || code == .placemarkNotFound
    }

    /// MapKit wraps the error of the network in its own.
    private static func isOffline(_ error: Error) -> Bool {
        var next: NSError? = error as NSError
        for _ in 0..<4 {
            guard let e = next else { return false }
            if e.domain == NSURLErrorDomain && [NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff].contains(e.code) { return true }
            next = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
