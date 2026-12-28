import Foundation

// Stand-ins for ci/gps_same.sh: what the method uses of Core Location and of the app.

struct CLLocation {
    struct Coordinate { var latitude, longitude: Double }
    var coordinate: Coordinate
    var horizontalAccuracy, speed, course: Double
    var timestamp: Date
}
final class CLLocationManager {}
final class Recorder {
    var points: [PathPoint] = []
    func add(_ p: PathPoint) { points.append(p) }
}

class Model {
    var currentTrip: Trip?
    var energy = EnergyEstimator()
    var distance = DistanceAccumulator()
    var currentAssist: Int? = 2
    /// Speed and age of each one that counted.
    var heard: [[Double]] = []
    func heardGPS(mps: Double, age: Double = 0) { heard.append([mps, (age * 10).rounded()]) }
}
final class Before: Model {}
final class After: Model {
    var now = 0.0
    var clock: () -> Double { { [self] in now } }
    var filter: PathFilter?, path = PathLine(), power = PowerLog(), position: GPSFix?
    let recorder = Recorder()
}
