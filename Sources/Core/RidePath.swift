import Foundation

/// One point of a ride's path.
struct PathPoint: Codable, Equatable {
    /// Seconds. In a file since the ride began, as in the file of its battery readings, so the two can be laid over each other.
    var t: Double
    var lat: Double
    var lon: Double
    /// Metres a second. Nil when GPS did not know.
    var mps: Double?
    /// No line leads here from the point before: the signal was gone, or the app was.
    var brk = false

    var spot: Spot { Spot(lat: lat, lon: lon) }
}

extension PathPoint {
    /// A file names a break only where there is one.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(t: try c.decode(Double.self, forKey: .t), lat: try c.decode(Double.self, forKey: .lat),
                  lon: try c.decode(Double.self, forKey: .lon), mps: try c.decodeIfPresent(Double.self, forKey: .mps),
                  brk: try c.decodeIfPresent(Bool.self, forKey: .brk) ?? false)
    }
}

/// Where a ride went. It is kept in its own file on this phone and goes nowhere else: not into a log, a CSV or a backup.
struct RidePath: Codable, Equatable {
    /// Seconds that a point counts for beyond its own time where the line ends. Battery readings come every 1.2 s.
    static let reach = 1.5

    var tripID: UUID
    var points: [PathPoint]

    /// What a person reads in place of a path. Nil when there is one. `since`: when an app that records paths was first started here.
    /// Every ride after that gets a file. If one has none, the disk was full, or the phone was set up from a backup, where no paths
    /// are. Nobody knows which, so the words do not say.
    static func note(hasFile: Bool, path: RidePath?, start: Date, since: Date?) -> String? {
        guard hasFile else {
            return since.map { start < $0 } == true ? "This ride is from before the app recorded paths." : "No path was saved for this ride."
        }
        guard let path else { return "The path of this ride cannot be read." }
        return path.points.isEmpty ? "No path: location was off, or GPS found no good signal." : nil
    }

    /// The first point with the highest speed. Nil when GPS never told one.
    var topSpeed: PathPoint? {
        points.reduce(nil) { best, p in (p.mps ?? 0) > (best?.mps ?? 0) ? p : best }
    }

    /// The point nearest in time. Nil in a gap, and before and after the path.
    func point(at t: Double) -> PathPoint? {
        guard t.isFinite else { return nil }
        // The first point that is later.
        var low = 0, high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].t <= t { low = middle + 1 } else { high = middle }
        }
        let before = low > 0 ? points[low - 1] : nil, after = low < points.count ? points[low] : nil
        guard let near = [before, after].compactMap({ $0 }).min(by: { abs($0.t - t) < abs($1.t - t) }) else { return nil }
        let isOnLine = before != nil && after?.brk == false
        return isOnLine || abs(near.t - t) <= Self.reach ? near : nil
    }

    /// The path in the colours of its battery amps. `samples`: the ride's own, in order.
    func runs(samples: [PowerSample]) -> [ColorRun] { line(samples: samples).runs }

    func line(samples: [PowerSample]) -> PathLine {
        var line = PathLine(), next = 0
        for p in points {
            while next < samples.count && samples[next].t <= p.t { next += 1 }
            let last = next > 0 ? samples[next - 1] : nil
            line.add(p, amps: last.flatMap { p.t - $0.t <= PowerLog.gap ? $0.amps : nil })
        }
        return line
    }
}

/// The five steps of battery amps on a map, and "no reading".
enum AmpBand: Int, CaseIterable {
    case none, under5, to15, to25, to40, over40

    init(_ amps: Double?) {
        switch amps {
        case nil: self = .none
        case let a? where a < 5: self = .under5
        case let a? where a < 15: self = .to15
        case let a? where a < 25: self = .to25
        case let a? where a <= 40: self = .to40
        default: self = .over40
        }
    }

    /// For the legend.
    var words: String {
        switch self {
        case .none: return "no reading"
        case .under5: return "under 5 A"
        case .to15: return "5 to 15 A"
        case .to25: return "15 to 25 A"
        case .to40: return "25 to 40 A"
        case .over40: return "over 40 A"
        }
    }
}

/// A piece of the path in one colour. Always two places or more. The next piece begins where this one ends, unless there is a gap.
struct ColorRun: Equatable {
    let band: AmpBand
    fileprivate(set) var spots: [Spot]

    init(band: AmpBand, spots: [Spot]) {
        self.band = band
        self.spots = spots
    }
}

/// A path that grows. Only the last run ever changes, by getting longer; those before it are finished.
struct PathLine: Equatable {
    private(set) var runs: [ColorRun] = []
    /// Where the path begins.
    private(set) var start: Spot?
    /// The end of the line. Nil where it has just broken.
    private var end: Spot?
    /// The last run can still grow.
    private var isOpen = false

    /// `amps`: the last battery reading when the bike was there, not older than 3 s. Nil when there was none.
    mutating func add(_ p: PathPoint, amps: Double?) {
        if start == nil { start = p.spot }
        guard let from = end, !p.brk else {
            end = p.spot
            isOpen = false
            return
        }
        // A bike that stands draws nothing.
        guard from != p.spot else { return }
        end = p.spot
        let band = AmpBand(amps)
        if isOpen && runs.last?.band == band {
            runs[runs.count - 1].spots.append(p.spot)
        } else {
            runs.append(ColorRun(band: band, spots: [from, p.spot]))
            isOpen = true
        }
    }

    /// The part of the ride before the app was closed. It is read from disk while new fixes already come in.
    mutating func put(before old: RidePath, samples: [PowerSample]) {
        let first = old.line(samples: samples)
        guard let begin = first.start else { return }
        runs = first.runs + runs
        start = begin
    }
}
