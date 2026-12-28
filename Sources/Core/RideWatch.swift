import Foundation

/// The speeds the phone knows, how old they are, and whether the riding page shows.
struct RideWatch {
    enum Source { case gps, display }
    struct Speed: Equatable {
        var kmh: Double
        var source: Source
        var mph: Double { kmh / 1.609344 }
    }

    /// An older speed is not shown any more, and does not count.
    static let fresh = 5.0
    /// The riding page has no visible controls. If the bike stays connected but nothing tells a speed for this long, it goes.
    static let longestSilence = 30.0
    /// The way out by hand, for a speed that is wrong and stays: a finger that stays on the numbers this long.
    static let hold = 1.0
    static let holdWords = "Hold to leave this screen"

    private var gps: (kmh: Double, t: Double)?
    private var display: (kmh: Double, t: Double)?
    private var gate = RidingGate()
    /// Since when a finger has been down on the riding page.
    private var touchedAt: Double?

    var isRiding: Bool { gate.isRiding }
    /// Somebody left it by hand, and the bike has not stood since.
    var isLeft: Bool { gate.isLeft }
    var isTouched: Bool { touchedAt != nil }

    /// `age` is how long ago the phone measured it. One that comes late does not replace a newer one.
    mutating func gps(mps: Double, at now: Double, age: Double = 0) {
        let t = now - max(0, age)
        if let last = gps, t < last.t { return }
        gps = (mps * 3.6, t)
    }
    mutating func display(kmh: Double, at t: Double) { display = (kmh, t) }

    func gpsKmh(at now: Double) -> Double? { Self.value(gps, now) }
    func displayKmh(at now: Double) -> Double? { Self.value(display, now) }

    /// When the one that `speed` gives was measured.
    func readAt(_ now: Double) -> Double? { gpsKmh(at: now) != nil ? gps?.t : displayKmh(at: now) != nil ? display?.t : nil }

    /// GPS first, then the display.
    func speed(at now: Double) -> Speed? {
        gpsKmh(at: now).map { Speed(kmh: $0, source: .gps) } ?? displayKmh(at: now).map { Speed(kmh: $0, source: .display) }
    }

    /// Call on every reading and once a second. `blocked`: the wheelie screen is open. The riding page comes only with a
    /// bike, or every walk and every drive would be a ride. Once there, it outlasts a lost link.
    @discardableResult
    mutating func update(now: Double, linked: Bool, blocked: Bool) -> Bool {
        let speed = speed(at: now)
        let silence = now - max(gps?.t ?? -.infinity, display?.t ?? -.infinity)
        let isLost = speed == nil && (!linked || silence >= Self.longestSilence)
        if let since = touchedAt, now - since >= Self.hold { leave() }
        gate.update(mph: speed?.mph, now: now, blocked: blocked || isLost || (!linked && !gate.isRiding))
        // A finger counts for the screen that it was put on, and not for the next one.
        if !gate.isRiding { touchedAt = nil }
        return gate.isRiding
    }

    /// Only the riding page has touches that count here.
    mutating func touch(isDown: Bool, at now: Double) { touchedAt = isDown && gate.isRiding ? now : nil }

    /// It comes back when the bike has stood for as long as it takes to end a ride, and then moves.
    mutating func leave() {
        touchedAt = nil
        gate.leave()
    }

    private static func value(_ v: (kmh: Double, t: Double)?, _ now: Double) -> Double? {
        guard let v = v, now >= v.t, now - v.t < fresh else { return nil }
        return v.kmh
    }
}
