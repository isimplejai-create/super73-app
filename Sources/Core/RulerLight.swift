import Foundation

/// The last minute of battery amps, carried by the ruler's marks: newest at the top, by the front wheel.
/// It is light, not a number, so it may use the glide between readings.
enum RulerLight {
    struct Mark: Equatable {
        /// 0 to 1.05; 1 is the 50 A limit.
        var amount: Double
        /// 1 for now, falling to 0.28 for a minute ago.
        var fade: Double
    }

    /// One mark every half inch, from the bottom of the ruler to its top.
    static let count = 141
    static let seconds = 60.0

    /// Nil where the ruler stays plain: no reading then, or no current.
    static func marks(_ log: PowerLog, now: Double) -> [Mark?] {
        (0..<count).map { i in
            let age = 1 - Double(i) / Double(count - 1)
            guard let amps = log.glide(at: now - PowerLog.lag - age * seconds, series: .amps) else { return nil }
            let amount = (amps / 50).clamped(0, 1.05)
            return amount < 0.01 ? nil : Mark(amount: amount, fade: 1 - age * 0.72)
        }
    }
}
