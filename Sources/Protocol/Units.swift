import Foundation

// Units, GPS distance and the energy estimate. Pure logic. Python twin: reference/protocol_ref.py

enum Units {
    static let metersPerMile = 1609.344
    static func kmhToMph(_ kmh: Double) -> Double { kmh * 1000.0 / metersPerMile }
    static func mpsToKmh(_ mps: Double) -> Double { mps * 3.6 }
    static func mpsToMph(_ mps: Double) -> Double { mps * 3600.0 / metersPerMile }
    static func metersToMiles(_ m: Double) -> Double { m / metersPerMile }
    static func metersToKm(_ m: Double) -> Double { m / 1000.0 }

    static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let r = 6371008.8
        let rad = Double.pi / 180.0
        let p1 = lat1 * rad, p2 = lat2 * rad
        let dp = p2 - p1, dl = (lon2 - lon1) * rad
        let a = pow(sin(dp / 2), 2) + cos(p1) * cos(p2) * pow(sin(dl / 2), 2)
        return 2 * r * asin(min(1.0, a.squareRoot()))
    }
}

enum SpeedUnit: String, Codable, CaseIterable, Identifiable {
    case mph, kmh
    var id: String { rawValue }
    var label: String { self == .mph ? "mph" : "km/h" }
    var distanceLabel: String { self == .mph ? "mi" : "km" }
    func speed(kmh: Double) -> Double { self == .mph ? Units.kmhToMph(kmh) : kmh }
    func distance(meters: Double) -> Double { self == .mph ? Units.metersToMiles(meters) : Units.metersToKm(meters) }
    func distance(miles: Double) -> Double { self == .mph ? miles : miles * Units.metersPerMile / 1000.0 }
    /// Wh per mile shown as Wh/mi or Wh/km.
    func energy(whPerMile: Double) -> Double { self == .mph ? whPerMile : whPerMile * 1000.0 / Units.metersPerMile }
    var energyLabel: String { self == .mph ? "Wh/mi" : "Wh/km" }
}

/// GPS trip distance: fixes worse than 25 m are skipped; steps under 3 m are held until they add up.
struct DistanceAccumulator {
    static let maxAccuracy = 25.0
    static let minStep = 3.0
    private(set) var total = 0.0
    private var anchor: (lat: Double, lon: Double)? = nil

    mutating func reset() {
        total = 0
        anchor = nil
    }

    /// Returns the meters added by this fix.
    @discardableResult
    mutating func add(lat: Double, lon: Double, accuracy: Double) -> Double {
        if accuracy < 0 || accuracy > Self.maxAccuracy { return 0.0 }
        guard let a = anchor else {
            anchor = (lat, lon)
            return 0.0
        }
        let d = Units.haversineMeters(lat1: a.lat, lon1: a.lon, lat2: lat, lon2: lon)
        if d < Self.minStep { return 0.0 }
        total += d
        anchor = (lat, lon)
        return d
    }
}

/// Wh per mile per assist level from battery % drops over GPS distance. 1 % = about 8.5 Wh (estimate).
/// The first drop only sets the baseline; a rise re-bases; distance between two drops is shared by level.
struct EnergyEstimator: Codable, Equatable {
    static let whPerPercent = 8.5
    static let minMiles = 0.5
    static let minWh = 17.0

    var wh = [Double](repeating: 0, count: 5)
    var mi = [Double](repeating: 0, count: 5)
    var seg = [Double](repeating: 0, count: 5)
    var last: Int? = nil
    var primed = false

    mutating func addDistance(level: Int, miles: Double) {
        if (0...4).contains(level) && miles > 0 { seg[level] += miles }
    }

    mutating func soc(_ pct: Int) {
        guard let l = last else {
            last = pct
            return
        }
        if pct < l {
            if primed {
                let total = seg.reduce(0, +)
                if total > 0 {
                    let e = Double(l - pct) * Self.whPerPercent
                    for i in 0..<5 {
                        wh[i] += e * seg[i] / total
                        mi[i] += seg[i]
                    }
                }
            }
            primed = true
            seg = [Double](repeating: 0, count: 5)
            last = pct
        } else if pct > l {
            seg = [Double](repeating: 0, count: 5)
            last = pct
            primed = false
        }
    }

    func whPerMile(level: Int) -> Double? {
        guard (0...4).contains(level) else { return nil }
        if mi[level] >= Self.minMiles && wh[level] >= Self.minWh { return wh[level] / mi[level] }
        return nil
    }

    var overallWhPerMile: Double? {
        let w = wh.reduce(0, +), m = mi.reduce(0, +)
        if m >= Self.minMiles && w >= Self.minWh { return w / m }
        return nil
    }

    func rangeMiles(level: Int, percent: Int) -> Double? {
        guard let w = whPerMile(level: level) ?? overallWhPerMile, w > 0 else { return nil }
        return Double(percent) * Self.whPerPercent / w
    }

    /// Forget the learned numbers but keep the current baseline logic fresh.
    mutating func clearHistory() {
        self = EnergyEstimator()
    }
}
