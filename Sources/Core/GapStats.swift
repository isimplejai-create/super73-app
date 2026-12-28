// For the timing check on the build machine (LoopTiming). Not in the app on a phone. Linux only runs its tests.
#if targetEnvironment(simulator) || os(Linux)
/// How even a row of sends was. Times and gaps in milliseconds.
struct GapStats {
    let sends: Int
    let median, p99, worst: Double
    /// Shortest first.
    private let gaps: [Double]

    /// Nil when there is no gap to measure.
    init?(sends times: [Double]) {
        self.init(waits: zip(times.dropFirst(), times).map { $0 - $1 })
    }

    /// The same for times that somebody had to wait.
    init?(waits: [Double]) {
        guard !waits.isEmpty else { return nil }
        sends = waits.count + 1
        gaps = waits.sorted()
        let n = gaps.count
        median = (gaps[(n - 1) / 2] + gaps[n / 2]) / 2
        // The shortest gap that at least 99 of 100 do not pass.
        p99 = gaps[(n * 99 + 99) / 100 - 1]
        worst = gaps[n - 1]
    }

    func over(_ limit: Double) -> Int { gaps.filter { $0 > limit }.count }
}
#endif
