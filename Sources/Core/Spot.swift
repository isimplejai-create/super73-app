import Foundation

/// A place on the earth, in degrees. Plain numbers, so that everything about paths and routes can be tested without a map.
struct Spot: Equatable {
    var lat: Double
    var lon: Double

    var isValid: Bool { abs(lat) <= 90 && abs(lon) <= 180 }

    /// Along the surface (haversine), on the same earth as build 8's distance.
    func meters(to other: Spot) -> Double {
        let rad = Double.pi / 180, p1 = lat * rad, p2 = other.lat * rad
        let a = pow(sin((p2 - p1) / 2), 2) + cos(p1) * cos(p2) * pow(sin((other.lon - lon) * rad / 2), 2)
        return 2 * 6371008.8 * asin(min(1, a.squareRoot()))
    }
}

/// One reading of the phone's location, as the app's one location manager gave it. Only in memory, never written as it is.
struct GPSFix: Equatable {
    /// On the app's one clock: when the phone measured it, not when it was heard.
    var t: Double
    var spot: Spot
    /// Metres. Negative is "not known".
    var accuracy: Double
    /// Nil is "not known", for both.
    var mps: Double?
    /// Degrees from north, clockwise.
    var course: Double?
}
