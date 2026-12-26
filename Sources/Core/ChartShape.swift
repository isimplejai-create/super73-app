import Foundation

struct ChartPoint: Equatable {
    var x, y: Double
}

/// Where the chart is on the screen: 60 seconds wide, ending a moment ago.
struct ChartFrame: Equatable {
    static let seconds = 60.0
    var x0, y0, x1, y1: Double

    func x(at t: Double, now: Double) -> Double {
        x1 - (now - PowerLog.lag - t) / Self.seconds * (x1 - x0)
    }

    func time(atX x: Double, now: Double) -> Double {
        now - PowerLog.lag - Self.seconds * (1 - ((x - x0) / (x1 - x0)).clamped(0, 1))
    }

    func y(_ value: Double, _ series: PowerSeries) -> Double {
        let r = series.range
        return y1 - ((value - r.lowerBound) / (r.upperBound - r.lowerBound)).clamped(0, 1) * (y1 - y0)
    }
}

/// The line of the chart. Its ends may lie outside the frame, so the line runs on to the edge: clip it.
struct ChartShape {
    /// Lines that are not joined to each other, because nobody knows what happened in between.
    private(set) var runs: [[ChartPoint]] = []
    /// The real readings, only those inside the frame.
    private(set) var points: [ChartPoint] = []
    private(set) var peak: PowerSample?

    init(_ log: PowerLog, series: PowerSeries, now: Double, in frame: ChartFrame) {
        let end = now - PowerLog.lag, start = end - ChartFrame.seconds
        // One reading more on each side. The curve between two readings is then right from the moment it is seen.
        for run in log.runs(from: start - PowerLog.gap, to: now) {
            guard let last = run.last, last.t >= start || run.count > 1 else { continue }
            var line = run.map { ChartPoint(x: frame.x(at: $0.t, now: now), y: frame.y(series.value($0), series)) }
            // The latest value is drawn on until it is too old to speak for now.
            if last.t < end, let v = log.glide(at: end, series: series), log.latest(at: end) == last {
                line.append(ChartPoint(x: frame.x1, y: frame.y(v, series)))
            }
            guard line[line.count - 1].x >= frame.x0, line[0].x <= frame.x1 else { continue }
            runs.append(line)
            points += run.filter { $0.t >= start && $0.t <= end }
                .map { ChartPoint(x: frame.x(at: $0.t, now: now), y: frame.y(series.value($0), series)) }
        }
        peak = log.peak(from: start, to: end, series: series)
    }

    /// The reading nearest to a finger.
    static func reading(_ log: PowerLog, atX x: Double, now: Double, in frame: ChartFrame) -> PowerSample? {
        let end = now - PowerLog.lag
        return log.nearest(to: frame.time(atX: x, now: now), from: end - ChartFrame.seconds, to: end)
    }

    /// The chart in words, for VoiceOver.
    static func spoken(_ log: PowerLog, series: PowerSeries, now: Double) -> String {
        guard let peak = log.peak(from: now - ChartFrame.seconds, to: now, series: series) else {
            return "No readings in the last 60 seconds."
        }
        let current = log.latest(at: now).map { "Now \(series.full($0))." } ?? "No reading now."
        let ago = Int((now - peak.t).rounded())
        return "\(current) Highest in the last 60 seconds \(series.full(peak)), \(ago) seconds ago."
    }
}
