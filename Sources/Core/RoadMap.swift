import Foundation

// What the map shows, worked out without a map.

extension GPSFix {
    /// Shown as where the bike was, not where it is.
    func isOld(at now: Double) -> Bool { now - t >= RideWatch.fresh }
}

extension Spot {
    /// The place so many metres away, for a few kilometres at most. `toward`: degrees from north, clockwise.
    func moved(_ meters: Double, toward degrees: Double) -> Spot {
        let degree = 6371008.8 * Double.pi / 180, a = degrees * .pi / 180
        return Spot(lat: lat + meters * cos(a) / degree, lon: lon + meters * sin(a) / (degree * max(0.01, cos(lat * .pi / 180))))
    }
}

/// Which way the bike points. GPS knows the course of something that moves; the compass knows the way a standing phone looks.
struct RoadHeading {
    /// Nil until one of the two has said something.
    private(set) var degrees: Double?
    private var needle: Double?
    private var hasCourse = false

    /// Call it with every fix, and again when time passes: an old course is none.
    mutating func heard(_ fix: GPSFix, now: Double) {
        if !fix.isOld(at: now), let course = fix.course, let mps = fix.mps, mps * 3600 / 1609.344 > RidingGate.on {
            degrees = course
            hasCourse = true
        } else {
            hasCourse = false
            degrees = needle ?? degrees
        }
    }

    /// Nil: this phone has none, or it does not know.
    mutating func compass(_ new: Double?) {
        needle = new
        if !hasCourse { degrees = new ?? degrees }
    }
}

/// Whether the map goes with the bike. A drag stops that. The button brings it back, and while riding it comes back by itself.
struct MapFollow: Equatable {
    static let back = 10.0
    /// Metres from the camera to the ground: at 25 mph, the next half minute of road.
    static let usual = 1200.0
    /// The bike stands this share of the camera's distance below the middle.
    static let ahead = 0.1

    private(set) var isOn = true
    /// All of a route is in sight, which somebody who stands wants to see.
    private(set) var isWide = false
    private var isTouched = false
    private var since: Double?

    mutating func moved(at now: Double) { (isOn, isWide, isTouched, since) = (false, false, true, now) }
    mutating func look(at now: Double) { (isOn, isWide, isTouched, since) = (false, true, false, now) }

    mutating func lifted(at now: Double) {
        isTouched = false
        if !isOn { since = now }
    }

    mutating func center() { self = MapFollow() }

    mutating func update(now: Double, isMoving: Bool) {
        guard !isOn, let since else { return }
        if now < since { self.since = now } else if isMoving && !isTouched && (isWide || now - since >= Self.back) { center() }
    }

    /// Two fingers choose how much is seen. From too near or too far it goes back to the usual, or the road would be lost.
    static func distance(kept: Double) -> Double { kept >= 250 && kept <= 6000 ? kept : usual }

    static func center(_ spot: Spot, heading: Double?, distance: Double) -> Spot {
        heading.map { spot.moved(distance * ahead, toward: $0) } ?? spot
    }
}

/// Where to look from so that all of these places are in sight, with north at the top.
struct MapFrame: Equatable {
    /// The part of the screen that has the map, and what to keep free around the places.
    struct View { var width, height, top, side, bottom: Double }
    /// Metres that the map shows from top to bottom, for each metre of distance. Measured in pictures of two heights.
    static let sees = 0.546
    /// Metres from top to bottom at least.
    private static let least = 250.0

    let center: Spot
    let distance: Double

    init?(_ spots: [Spot], in v: View) {
        guard let first = spots.first, v.width > 0, v.height > 0 else { return nil }
        var low = first, high = first
        for s in spots {
            low = Spot(lat: min(low.lat, s.lat), lon: min(low.lon, s.lon))
            high = Spot(lat: max(high.lat, s.lat), lon: max(high.lon, s.lon))
        }
        let middle = Spot(lat: (low.lat + high.lat) / 2, lon: (low.lon + high.lon) / 2)
        let up = low.meters(to: Spot(lat: high.lat, lon: low.lon)), wide = Spot(lat: middle.lat, lon: low.lon).meters(to: Spot(lat: middle.lat, lon: high.lon))
        let scale = max(up / max(20, v.height - v.top - v.bottom), wide / max(20, v.width - 2 * v.side), Self.least / v.height)   // metres in a point
        distance = scale * v.height / Self.sees
        center = middle.moved((v.top - v.bottom) / 2 * scale, toward: 0)
    }
}

/// When the map cannot load, the path and the position are drawn on a plain ground.
struct MapSignal: Equatable {
    /// Seconds until a failed map gets another try. MapKit does not say when the signal is back.
    static let again = 20.0

    private var hasNetwork = true
    private var failedAt: Double?

    var isPlain: Bool { !hasNetwork || failedAt != nil }

    mutating func network(_ isThere: Bool) {
        hasNetwork = isThere
        failedAt = nil
    }

    mutating func failed(at now: Double) { if failedAt == nil { failedAt = now } }

    mutating func update(now: Double) {
        guard let at = failedAt else { return }
        if now < at { failedAt = now } else if now - at >= Self.again { failedAt = nil }
    }
}

/// What has to change on a map so that it shows the path again. Only the last piece is made again with each new place.
/// Hundreds of finished pieces would slow a map down, so they are put together, a sheet at a time.
struct PathDrawing {
    /// Places in a piece. A long run in one colour is cut, or its last piece would cost more with every metre.
    static let longest = 200
    /// Pieces in a sheet.
    static let sheet = 100

    struct Change: Equatable {
        /// Take away everything first: it is another path.
        var isAll = false
        /// New finished sheets.
        var sheets: [[ColorRun]] = []
        /// So many of the single pieces stay. Those after them go, and `pieces` come in their place.
        var keep = 0
        var pieces: [ColorRun] = []
    }

    private struct Mark: Equatable {
        let band: AmpBand
        let first, last: Spot
        let count: Int
        init(_ r: ColorRun) { (band, first, last, count) = (r.band, r.spots[0], r.spots[r.spots.count - 1], r.spots.count) }
    }

    private var begin: Spot?
    /// Where the single pieces begin: a run, and a place in it.
    private var run = 0, spot = 0
    private var tail: [Mark] = []

    mutating func update(_ runs: [ColorRun]) -> Change {
        var change = Change()
        if begin != runs.first?.spots.first || runs.count < run + (tail.isEmpty ? 0 : 1) {
            self = PathDrawing()
            begin = runs.first?.spots.first
            change.isAll = true
        }
        var pieces: [ColorRun] = [], ends: [(run: Int, spot: Int)] = []
        var i = run, from = spot
        while i < runs.count {
            let spots = runs[i].spots, to = min(from + Self.longest, spots.count)
            if to - from >= 2 { pieces.append(ColorRun(band: runs[i].band, spots: Array(spots[from..<to]))) }
            // The next piece begins where this one ends.
            if to < spots.count { from = to - 1 } else { (i, from) = (i + 1, 0) }
            if ends.count < pieces.count { ends.append((i, from)) }
        }
        // The last piece can still grow, so it is never in a sheet.
        var marks = pieces.map(Mark.init), done = 0
        while pieces.count - done > Self.sheet {
            change.sheets.append(Array(pieces[done..<(done + Self.sheet)]))
            done += Self.sheet
            (run, spot) = ends[done - 1]
        }
        marks.removeFirst(done)
        if done == 0 { change.keep = zip(tail, marks).prefix { $0 == $1 }.count }
        change.pieces = Array(pieces[(done + change.keep)...])
        tail = marks
        return change
    }
}
