// For the build machine only, like Demo.swift.
#if targetEnvironment(simulator)
import MapKit

/// Asks Apple for real ways between public landmarks and writes down what comes back: whether a bike route can be asked for by its
/// number, what the sentences look like, where on the line each one belongs, and what the app makes of it. No place in it has
/// anything to do with a ride.
@MainActor
enum RouteCheck {
    private static let ways: [(name: String, from: Spot, to: Spot)] = [
        ("San Francisco, Ferry Building to Conservatory of Flowers", Spot(lat: 37.7955, lon: -122.3937), Spot(lat: 37.7717, lon: -122.4603)),
        ("Dublin, Phoenix Park, Wellington Monument to Acres Road", Spot(lat: 53.3515, lon: -6.3055), Spot(lat: 53.3546, lon: -6.3247)),
    ]

    /// In a city where Apple may have no bike routes: what does it answer then?
    private static let elsewhere = (name: "Cairo, Tower to Egyptian Museum", from: Spot(lat: 30.0459, lon: 31.2243), to: Spot(lat: 30.0478, lon: 31.2336))

    static func run() async -> String {
        var lines: [String] = []
        let kinds: [(String, MKDirectionsTransportType)] = [("bike", MKDirectionsTransportType(rawValue: 1 << 3)), ("car", .automobile)]
        for way in ways + [elsewhere] {
            for (kind, type) in kinds {
                lines.append("== \(way.name), \(kind)")
                let request = MKDirections.Request()
                request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(way.from)))
                request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(way.to)))
                request.transportType = type
                request.highwayPreference = .avoid
                do {
                    let routes = try await MKDirections(request: request).calculate().routes
                    lines += routes.prefix(1).flatMap(describe)
                    if routes.isEmpty { lines.append("no routes") }
                } catch {
                    let e = error as NSError
                    lines.append("error \(e.domain) \(e.code)")
                }
            }
        }
        // The app's own way of asking, with its own reading of the answer.
        for way in ways + [elsewhere] {
            var there = WayThere(), next: WayThere.Ask? = there.go(to: Destination(name: "the end", spot: way.to), from: way.from, now: 0)
            let apple = AppleMaps()
            while let ask = next {
                let answer = await withCheckedContinuation { done in apple.route(ask) { done.resume(returning: $0) } }
                next = there.answer(ask.id, answer, now: 1)
            }
            lines.append("== The app, \(way.name): \(there.info(isMetric: false)), next: \(there.guide?.turn?.spoken(isMetric: false) ?? "nothing")")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func describe(_ route: MKRoute) -> [String] {
        let line = AppleMaps.spots(route.polyline), bends = RouteBends(line)
        let steps = route.steps.map { (words: $0.instructions, line: AppleMaps.spots($0.polyline)) }
        var out = ["type \(route.transportType.rawValue), highways \(route.hasHighways), \(Int(route.distance)) m, \(line.count) places, \(steps.count) steps"]
        func along(_ spot: Spot?) -> Double {
            spot.map { RouteWalk(steps: [.init(words: "", at: $0)], line: line).stepAlong[0] } ?? -1
        }
        for (i, step) in steps.enumerated() {
            let (a, b) = (along(step.line.first), along(step.line.last))
            out.append("\(i) \"\(step.words)\" from \(Int(a)) to \(Int(b)) m, bends \(Int(bends.degrees(at: a))) and \(Int(bends.degrees(at: b))), "
                + "short \"\(TurnWords.short(step.words))\", arrow \(bends.way(at: b, said: step.words).rawValue)")
        }
        if route.distance < 4000 {
            out.append("line " + line.map { String(format: "%.6f,%.6f", $0.lat, $0.lon) }.joined(separator: " "))
        }
        return out
    }
}
#endif
