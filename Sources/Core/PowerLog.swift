import Foundation

// Battery readings from record 0401 and the short history the amps chart is drawn from.

/// One reading the bike sent. `t` is in seconds on the caller's clock, which must never go back and
/// must keep counting while the phone sleeps (ContinuousClock, not systemUptime), or a sleep would
/// look like no time at all and the chart would join readings from either side of it.
struct PowerSample: Codable, Equatable {
    var t: Double
    var mV: Int
    var mA: Int

    var volts: Double { Double(mV) / 1000.0 }
    /// Positive while the battery is giving. Negated as an integer, so zero never prints as "-0.0".
    var amps: Double { Double(-mA) / 1000.0 }
    var watts: Double { volts * amps }
    /// The bike sends exactly 0 when the current is too small for it to measure.
    var isUnderFloor: Bool { mA == 0 }
    var isCharging: Bool { mA > 0 }
}

enum PowerSeries: String, CaseIterable {
    case amps, watts, volts

    func value(_ s: PowerSample) -> Double {
        switch self {
        case .amps: return s.amps
        case .watts: return s.watts
        case .volts: return s.volts
        }
    }

    /// The number alone, to be shown next to `unit`. The two amps phrases already carry their unit.
    func text(_ s: PowerSample) -> String {
        switch self {
        case .amps:
            if s.isUnderFloor { return "under 0.3 A" }
            if s.isCharging { return String(format: "charging %.1f A", -s.amps) }
            return String(format: "%.1f", s.amps)
        case .watts:
            // Adding zero turns a rounded "-0" into "0".
            return String(format: "%.0f", s.watts.rounded() + 0)
        case .volts:
            return String(format: "%.1f", s.volts)
        }
    }

    /// The text with its unit exactly once, for where no separate unit is drawn.
    func full(_ s: PowerSample) -> String {
        if self == .amps && (s.isUnderFloor || s.isCharging) { return text(s) }
        return "\(text(s)) \(unit)"
    }

    var unit: String {
        switch self {
        case .amps: return "A"
        case .watts: return "W"
        case .volts: return "V"
        }
    }

    var label: String { "Battery \(rawValue)" }

    var range: ClosedRange<Double> {
        switch self {
        case .amps: return 0...58
        case .watts: return 0...2800
        case .volts: return 44...56
        }
    }

    var limit: Double? { self == .amps ? 50 : nil }
}

struct PowerLog {
    /// Readings this far apart are not joined: nobody knows what happened in between.
    static let gap = 3.0
    /// How far behind now the chart draws, so there is usually a next reading to glide toward.
    static let lag = 1.3
    static let keep = 90.0

    /// Oldest first, each later than the one before.
    private var samples: [PowerSample] = []

    /// Record 0401: ID, millivolts (u32) and milliamps (i32), low byte first.
    static func decode(_ raw: [UInt8], t: Double) -> PowerSample? {
        guard raw.count == 10, raw[0] == 0x04, raw[1] == 0x01 else { return nil }
        func word(_ i: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(raw[i + $1]) << (8 * $1) }
        }
        return PowerSample(t: t, mV: Int(word(2)), mA: Int(Int32(bitPattern: word(6))))
    }

    /// False, and nothing changes, for a reading that is not later than the last one.
    mutating func add(_ s: PowerSample) -> Bool {
        if let last = samples.last, !(s.t > last.t) { return false }
        samples.append(s)
        samples.removeFirst(samples.firstIndex { s.t - $0.t <= Self.keep } ?? 0)
        return true
    }

    private func span(_ from: Double, _ to: Double) -> [PowerSample] {
        samples.filter { $0.t >= from && $0.t <= to }
    }

    func runs(from: Double, to: Double) -> [[PowerSample]] {
        var runs: [[PowerSample]] = []
        for s in span(from, to) {
            if let last = runs.last?.last, s.t - last.t < Self.gap {
                runs[runs.count - 1].append(s)
            } else {
                runs.append([s])
            }
        }
        return runs
    }

    /// The line's value at `t`, eased between the readings on either side. Nil where there is nothing to draw.
    func glide(at t: Double, series: PowerSeries) -> Double? {
        guard let i = samples.lastIndex(where: { $0.t <= t }) else { return nil }
        let a = samples[i]
        if t == a.t { return series.value(a) }
        guard i + 1 < samples.count else { return t - a.t < Self.gap ? series.value(a) : nil }
        let b = samples[i + 1]
        guard b.t - a.t < Self.gap else { return nil }
        let k = (t - a.t) / (b.t - a.t)
        let q = k * k * (3 - 2 * k)
        return series.value(a) + (series.value(b) - series.value(a)) * q
    }

    func latest(at now: Double) -> PowerSample? {
        // A reading well ahead of `now` means the clock went back, and its age is unknown.
        guard let last = samples.last, now - last.t < Self.gap, last.t - now <= 1 else { return nil }
        return last
    }

    func peak(from: Double, to: Double, series: PowerSeries) -> PowerSample? {
        span(from, to).max { series.value($0) < series.value($1) }
    }

    func nearest(to t: Double, from: Double, to: Double) -> PowerSample? {
        span(from, to).min { abs($0.t - t) < abs($1.t - t) }
    }
}
