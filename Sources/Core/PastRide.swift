import Foundation

/// A ride from the list, with what was recorded during it: the marks on its map, and what was at each moment.
struct PastRide {
    /// The row of its numbers.
    static let captionSize = 15.0, valueSize = 20.0

    /// Battery readings in order. Their time is seconds since the ride began, like that of the path.
    let samples: [PowerSample]
    let path: RidePath?
    let runs: [ColorRun]
    /// How long the chart is.
    let seconds: Double
    let start, end, top: Spot?

    var hasReadings: Bool { !samples.isEmpty }
    var hasPath: Bool { start != nil }

    init(_ ride: Trip, samples: [PowerSample], path: RidePath?) {
        // A ride that ended by itself went on recording for a day after the last riding. That stays in its files, but it is not
        // what somebody wants to see. A little too long is only a clock that was set meanwhile.
        let long = ride.duration, last = max(samples.last?.t ?? 0, path?.points.last?.t ?? 0)
        let until = last > long + 3600 ? long + 60 : .infinity
        self.samples = samples.filter { $0.t <= until }
        self.path = path.map { RidePath(tripID: $0.tripID, points: $0.points.filter { $0.t <= until }) }
        runs = self.path?.runs(samples: self.samples) ?? []
        seconds = max(1, long, self.samples.last?.t ?? 0, self.path?.points.last?.t ?? 0)
        (start, end, top) = (self.path?.points.first?.spot, self.path?.points.last?.spot, self.path?.topSpeed?.spot)
    }

    /// What was at one moment. Each part is nil where nothing was heard.
    struct Moment: Equatable {
        var t: Double
        var reading: PowerSample?
        var spot: Spot?
        var mps: Double?
    }

    func moment(at time: Double) -> Moment {
        let t = min(max(0, time), seconds), point = path?.point(at: t)
        return Moment(t: t, reading: RideChart.reading(samples, at: t), spot: point?.spot, mps: point?.mps)
    }
}

/// Battery amps of a whole ride, as thin bars in the colours of the path. A bar stands for all readings of its time and is as high
/// as the highest of them, so a peak of a second is seen in a ride of hours. Where nothing was read there is no bar.
struct RideChart {
    struct Bar: Equatable {
        var x, amps: Double
        var band: AmpBand
    }
    /// Points from one bar to the next.
    static let step = 2.0
    /// The top of the chart, as in the live one.
    static let most = PowerSeries.amps.range.upperBound

    let seconds, width: Double
    private(set) var bars: [Bar] = []
    private(set) var peak: PowerSample?

    init(_ samples: [PowerSample], seconds: Double, width: Double) {
        (self.seconds, self.width) = (seconds, width)
        guard seconds > 0, width > 0 else { return }
        let count = Int(width / Self.step), long = seconds / Double(max(1, count))
        var next = 0
        for i in 0..<count {
            let end = i == count - 1 ? .infinity : Double(i + 1) * long
            var high = next > 0 && Double(i) * long - samples[next - 1].t < PowerLog.gap ? samples[next - 1].amps : nil
            var isFirst = true
            while next < samples.count && samples[next].t < end {
                // Its own readings count, and the one before only where it has none.
                high = isFirst ? samples[next].amps : max(high ?? 0, samples[next].amps)
                isFirst = false
                if samples[next].amps > (peak?.amps ?? -.infinity) { peak = samples[next] }
                next += 1
            }
            if let high { bars.append(Bar(x: (Double(i) + 0.5) * Self.step, amps: max(0, high), band: AmpBand(high))) }
        }
    }

    func x(at t: Double) -> Double { seconds > 0 ? t / seconds * width : 0 }
    func time(atX x: Double) -> Double { width > 0 ? min(1, max(0, x / width)) * seconds : 0 }

    /// The reading nearest to a moment, if there is one near.
    static func reading(_ samples: [PowerSample], at t: Double) -> PowerSample? {
        var low = 0, high = samples.count
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].t <= t { low = middle + 1 } else { high = middle }
        }
        let near = [low - 1, low].filter(samples.indices.contains).map { samples[$0] }.min { abs($0.t - t) < abs($1.t - t) }
        return near.flatMap { abs($0.t - t) < PowerLog.gap ? $0 : nil }
    }
}

/// How long after the start of a ride: 1:04, or 3:25:45.
func rideTime(_ seconds: Double) -> String {
    let s = Int(max(0, seconds))
    return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}
