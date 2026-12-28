import Foundation

/// Follows a route that somebody else worked out: where on it the bike is, the next turn, and whether it is still on it.
/// Plain numbers in, plain numbers out.
struct RouteWalk {
    struct Step: Equatable {
        var words: String
        /// Where it is to be done.
        var at: Spot
    }

    struct State: Equatable {
        /// The step ahead, as a place in `steps`. Nil when all are done.
        var next: Int?
        /// Along the route to that step, or to the end.
        var meters: Double
        var isOff: Bool
        var isDone: Bool
    }

    static let offMeters = 40.0, offSeconds = 5.0
    static let askEvery = 20.0
    static let doneMeters = 25.0
    /// Metres back along the route that are GPS and not the rider.
    static let noise = 30.0
    /// Metres by which another part of the route may be further away and still be the one the bike is on.
    private static let near = 10.0

    let steps: [Step]
    let line: [Spot]
    /// Metres.
    var length: Double { along.last ?? 0 }
    /// When a new route was asked for last. Goes into the next `RouteWalk`, or a bad answer would be asked for again at once.
    private(set) var askedAt: Double?

    /// How far each spot of the line is from its start.
    private let along: [Double]
    /// The same for each step.
    let stepAlong: [Double]
    private(set) var progress = 0.0
    private var offSince: Double?
    private var isOff = false

    init(steps: [Step], line: [Spot], askedAt: Double? = nil) {
        self.steps = steps
        self.line = line
        self.askedAt = askedAt
        var along: [Double] = [], sum = 0.0
        for (i, s) in line.enumerated() {
            if i > 0 { sum += line[i - 1].meters(to: s) }
            along.append(sum)
        }
        self.along = along
        // Each step from the one before it onward, because a route can pass one place twice.
        var from = 0
        stepAlong = steps.map { step in
            var best = (i: from, d: Double.infinity)
            for i in from..<max(from, line.count) {
                let (x, y) = Self.flat(line[i], step.at)
                let d = x * x + y * y
                if d < best.d { best = (i, d) }
                if d < 1 { break }
            }
            from = best.i
            return best.i < along.count ? along[best.i] : 0
        }
    }

    /// Metres east and north of `origin`. Right for places near it, and those are the ones that count.
    private static func flat(_ s: Spot, _ origin: Spot) -> (x: Double, y: Double) {
        let degree = 6371008.8 * Double.pi / 180
        return ((s.lon - origin.lon) * degree * cos(origin.lat * .pi / 180), (s.lat - origin.lat) * degree)
    }

    mutating func update(lat: Double, lon: Double, now: Double) -> State {
        let here = Spot(lat: lat, lon: lon)
        guard line.count > 1, here.isValid else { return state(isDone: false) }
        let degree = 6371008.8 * Double.pi / 180, wide = degree * cos(lat * .pi / 180)

        // The nearest place on every piece of the line, with its distance from here.
        var places: [(along: Double, d: Double)] = [], best = Double.infinity
        var a = (x: (line[0].lon - lon) * wide, y: (line[0].lat - lat) * degree)
        for i in 1..<line.count {
            let b = (x: (line[i].lon - lon) * wide, y: (line[i].lat - lat) * degree)
            let dx = b.x - a.x, dy = b.y - a.y, square = dx * dx + dy * dy
            let k = square > 0 ? min(1, max(0, -(a.x * dx + a.y * dy) / square)) : 0
            let x = a.x + k * dx, y = a.y + k * dy, d = (x * x + y * y).squareRoot()
            if d <= best + Self.near { places.append((along[i - 1] + k * (along[i] - along[i - 1]), d)) }
            best = min(best, d)
            a = b
        }
        // A route can use one street twice. It is the part that goes on from where the bike was.
        func cost(_ p: (along: Double, d: Double)) -> Double {
            let ahead = p.along - progress
            return (ahead >= 0 ? ahead : 10 - 2 * ahead) + 2 * (p.d - best)
        }
        if let at = places.filter({ $0.d <= best + Self.near }).min(by: { cost($0) < cost($1) })?.along,
           at > progress || progress - at > Self.noise { progress = at }

        if best <= Self.offMeters {
            offSince = nil
            isOff = false
        } else {
            if offSince.map({ now < $0 }) ?? true { (offSince, isOff) = (now, false) }
            isOff = now - (offSince ?? now) >= Self.offSeconds
        }
        // A round trip ends where it began, so being there is not enough.
        let isDone = here.meters(to: line[line.count - 1]) <= Self.doneMeters
            && (length - progress <= 2 * Self.doneMeters || progress > length / 2)
        return state(isDone: isDone)
    }

    private func state(isDone: Bool) -> State {
        let next = stepAlong.firstIndex { $0 > progress }
        return State(next: next, meters: (next.map { stepAlong[$0] } ?? length) - progress, isOff: isOff, isDone: isDone)
    }

    /// True when a new route is to be asked for now. Remembers it.
    mutating func asks(now: Double) -> Bool {
        guard isOff, askedAt.map({ now - $0 >= Self.askEvery || now < $0 }) ?? true else { return false }
        askedAt = now
        return true
    }
}
