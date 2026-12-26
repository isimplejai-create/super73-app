import Foundation

/// Seconds since the app started, on the one clock that every reading, the riding screen and the chart share.
/// It never goes back, and it keeps counting while the phone sleeps, which `systemUptime` does not.
enum RideClock {
    private static let start = ContinuousClock.now

    static var now: Double {
        let gone = start.duration(to: .now).components
        return Double(gone.seconds) + Double(gone.attoseconds) * 1e-18
    }
}
