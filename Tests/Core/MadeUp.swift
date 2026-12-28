import Foundation

/// Routes that nobody rode, on open water in the middle of the Atlantic. No test, demo or picture uses a real one.
enum MadeUp {
    static let start = Spot(lat: 50, lon: -30)

    /// `start`, moved by metres to the east and to the north.
    static func spot(_ east: Double, _ north: Double = 0) -> Spot {
        let degree = 6371008.8 * .pi / 180
        return Spot(lat: start.lat + north / degree, lon: start.lon + east / (degree * cos(start.lat * .pi / 180)))
    }

    static func fix(_ t: Double, _ east: Double, _ north: Double = 0, accuracy: Double = 5, mps: Double? = 8) -> GPSFix {
        GPSFix(t: t, spot: spot(east, north), accuracy: accuracy, mps: mps, course: nil)
    }

    static func point(_ t: Double, _ east: Double, _ north: Double = 0, mps: Double? = 8, brk: Bool = false) -> PathPoint {
        let spot = spot(east, north)
        return PathPoint(t: t, lat: spot.lat, lon: spot.lon, mps: mps, brk: brk)
    }

    /// The same track on every run.
    struct Noise {
        private var state: UInt64 = 73
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 40) / Double(1 << 24) * 2 - 1
        }
    }
}
