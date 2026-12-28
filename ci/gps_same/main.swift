// Gives the same fixes to the app before and after the path was added (ci/gps_same.sh).
import Foundation

var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "WRONG", what); if !ok { bad += 1 } }

var noise = MadeUp.Noise()
let before = Before(), after = After(), manager = CLLocationManager()
func same() -> Bool {
    before.currentTrip == after.currentTrip && before.energy == after.energy && before.heard == after.heard
        && before.distance.total == after.distance.total
}
var east = 0.0
func ride(_ seconds: Int) -> Bool {
    for i in 0..<seconds {
        after.now += 1
        east += 8
        let jump = noise.next() > 0.98 ? 600.0 : 0, spot = MadeUp.spot(east + 5 * noise.next() + jump, 5 * noise.next())
        let age = [0.2, 0.2, 0.2, 3.2, 7.2, -7.2][Int(abs(noise.next()) * 5.99)]
        // Unknown speeds, unknown accuracy, places from a tower: all that the phone may say.
        let loc = CLLocation(coordinate: .init(latitude: spot.lat, longitude: spot.lon),
                             horizontalAccuracy: [5, 5, 24, 60, -1][Int(abs(noise.next()) * 4.99)],
                             speed: noise.next() > 0.8 ? -1 : 8 + noise.next(), course: 90, timestamp: Date().addingTimeInterval(-age))
        _ = after.power.add(PowerSample(t: after.now - 0.5, mV: 50000, mA: -9000))
        let level = i % 7 == 0 ? nil : i / 60 % 5
        (before.currentAssist, after.currentAssist) = (level, level)
        before.locationManager(manager, didUpdateLocations: [loc])
        after.locationManager(manager, didUpdateLocations: [loc])
        if i % 90 == 0 { before.energy.soc(100 - i / 90); after.energy.soc(100 - i / 90) }
        if !same() { return false }
    }
    return true
}

check(ride(300), "300 fixes without a ride: the same speeds and energy")
check(after.recorder.points.isEmpty && after.path.runs.isEmpty, "and no path without a ride")
check(after.position != nil, "but a place for the map")
let trip = Trip(start: Date())
(before.currentTrip, after.currentTrip) = (trip, trip)
before.distance.reset(); after.distance.reset()
after.filter = PathFilter(from: after.now)
// Starting a ride starts the updates anew, and iOS may begin with the last place once more.
let again = MadeUp.spot(east), last = CLLocation(coordinate: .init(latitude: again.lat, longitude: again.lon), horizontalAccuracy: 5, speed: 8, course: 90,
                                                 timestamp: Date())
for _ in 0..<3 { after.now += 0.1; before.locationManager(manager, didUpdateLocations: [last]); after.locationManager(manager, didUpdateLocations: [last]) }
check(same() && after.currentTrip?.meters == 0 && after.recorder.points.count == 1, "the same place three times is no way")
check(ride(3000), "3000 fixes in a ride: the same speeds, distance, top speed and energy")
let meters = after.currentTrip?.meters ?? 0, top = after.currentTrip?.maxSpeedMps ?? 0
check(meters > 10_000 && top > 8 && after.energy.seg.reduce(0, +) + after.energy.mi.reduce(0, +) > 1, "which are not nothing: \(Int(meters)) m")
check(after.recorder.points.count > 500, "and a path of \(after.recorder.points.count) points")
check(after.path.runs.contains { $0.band == .to15 } && !after.path.runs.contains { $0.band == .over40 }, "in the colour of its amps")
let count = after.recorder.points.count
(before.currentTrip, after.currentTrip) = (nil, nil)
check(ride(100) && after.recorder.points.count == count, "and nothing after the ride")
print(bad == 0 ? "ALL OK" : "\(bad) WRONG"); exit(bad == 0 ? 0 : 1)
