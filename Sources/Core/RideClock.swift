import Foundation

/// Seconds since the app started, on the one clock that every reading, the riding page and the chart share.
/// It never goes back, and it keeps counting while the phone sleeps, which `systemUptime` does not.
enum RideClock {
    private static let start = ContinuousClock.now

    static var now: Double {
        let gone = start.duration(to: .now).components
        return Double(gone.seconds) + Double(gone.attoseconds) * 1e-18
    }

    /// Seconds since the phone was switched on, asleep or not. Nobody can set this one, and a new start of the app does not
    /// begin it again.
    static var sinceBoot: Double {
        #if canImport(Darwin)
        return Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) * 1e-9
        #else
        return ProcessInfo.processInfo.systemUptime
        #endif
    }
}
