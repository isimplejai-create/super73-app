import Foundation

/// The speeds the phone knows, how old they are, and whether the riding screen shows.
struct RideWatch {
    enum Source { case gps, display }
    struct Speed: Equatable {
        var kmh: Double
        var source: Source
        var mph: Double { kmh / 1.609344 }
    }

    /// An older speed is not shown any more, and does not count.
    static let fresh = 5.0
    /// The riding screen has no controls. If the bike stays connected but nothing tells a speed for this long, it goes.
    static let longestSilence = 30.0

    private var gps: (kmh: Double, t: Double)?
    private var display: (kmh: Double, t: Double)?
    private var gate = RidingGate()

    var isRiding: Bool { gate.isRiding }

    /// `age` is how long ago the phone measured it. One that comes late does not replace a newer one.
    mutating func gps(mps: Double, at now: Double, age: Double = 0) {
        let t = now - max(0, age)
        if let last = gps, t < last.t { return }
        gps = (mps * 3.6, t)
    }
    mutating func display(kmh: Double, at t: Double) { display = (kmh, t) }

    func gpsKmh(at now: Double) -> Double? { Self.value(gps, now) }
    func displayKmh(at now: Double) -> Double? { Self.value(display, now) }

    /// GPS first, then the display.
    func speed(at now: Double) -> Speed? {
        gpsKmh(at: now).map { Speed(kmh: $0, source: .gps) } ?? displayKmh(at: now).map { Speed(kmh: $0, source: .display) }
    }

    /// Call on every reading and once a second. `blocked`: the wheelie screen is open. The riding screen comes only with a
    /// bike, or every walk and every drive would be a ride. Once there, it outlasts a lost link.
    @discardableResult
    mutating func update(now: Double, linked: Bool, blocked: Bool) -> Bool {
        let speed = speed(at: now)
        let silence = now - max(gps?.t ?? -.infinity, display?.t ?? -.infinity)
        let isLost = speed == nil && (!linked || silence >= Self.longestSilence)
        gate.update(mph: speed?.mph, now: now, blocked: blocked || isLost || (!linked && !gate.isRiding))
        return gate.isRiding
    }

    private static func value(_ v: (kmh: Double, t: Double)?, _ now: Double) -> Double? {
        guard let v = v, now >= v.t, now - v.t < fresh else { return nil }
        return v.kmh
    }
}
