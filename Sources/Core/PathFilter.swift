import Foundation

/// Decides which GPS fixes become the path of a ride. It only ever leaves out: a bad fix is dropped, and where the signal was
/// gone the line breaks. Nothing is smoothed or filled in.
struct PathFilter {
    /// Metres. The same limit as build 8's distance.
    static let worst = 25.0
    /// Seconds. An older fix is one that the phone kept from before.
    static let oldest = 5.0
    /// Metres between two points.
    static let step = 3.0
    /// Seconds. A bike that stands gives a sign of life this often, or its place would look like a gap.
    static let rest = 10.0
    /// Seconds without a good fix. After more than this, the line breaks.
    static let gap = 10.0
    /// Metres a second, 69 mph. Nothing on this bike goes that fast, so it was the signal that jumped.
    static let fastest = 31.0
    /// Metres a second. Slower than this, GPS says that the bike stands.
    static let still = 0.5

    /// When the ride began, or this start of the app if that was later.
    private let begin: Double
    private var kept: (spot: Spot, t: Double)?
    /// The last fix that was good, whether it became a point or not.
    private var heard = -Double.infinity
    /// The next point has no line to the one before. The first one never has: after a restart of the app there is an older
    /// one on disk, and nobody knows the way between them.
    private var isBroken = true

    init(from begin: Double) { self.begin = begin }

    mutating func accept(_ fix: GPSFix, now: Double) -> PathPoint? {
        guard fix.spot.isValid, fix.accuracy >= 0, fix.accuracy <= Self.worst,
              fix.t >= begin, fix.t > heard, now - fix.t <= Self.oldest else { return nil }
        guard let last = kept else { return keep(fix.spot, fix) }
        let meters = last.spot.meters(to: fix.spot), seconds = fix.t - last.t
        // Two fixes a moment apart differ by what GPS does not know, which says nothing about speed.
        guard meters / max(1, seconds) <= Self.fastest else {
            isBroken = true
            return nil
        }
        if fix.t - heard > Self.gap { isBroken = true }
        heard = fix.t
        // While the bike stands, its place wanders about in the circle that GPS allows for.
        let stands = (fix.mps ?? .infinity) < Self.still && meters <= fix.accuracy
        guard meters < Self.step || stands else { return keep(fix.spot, fix) }
        // It is where it was, so the sign of life is given from there.
        return seconds >= Self.rest ? keep(last.spot, fix) : nil
    }

    private mutating func keep(_ spot: Spot, _ fix: GPSFix) -> PathPoint {
        defer { isBroken = false }
        kept = (spot, fix.t)
        heard = fix.t
        return PathPoint(t: fix.t, lat: spot.lat, lon: spot.lon, mps: fix.mps, brk: isBroken)
    }
}
