import Foundation

/// The mockup's spring (engine.js, class Spring): `v` is pulled toward `t` with stiffness `k` and damping `d`.
struct Spring: Equatable {
    /// Longer steps make a stiff spring overshoot and blow up, so a slow frame is cut into pieces.
    private static let maxStep = 0.008

    var v: Double
    var t: Double
    var s: Double
    var k: Double
    var d: Double

    init(_ v: Double, _ k: Double = 170, _ d: Double = 24) {
        self.v = v
        t = v
        s = 0
        self.k = k
        self.d = d
    }

    @discardableResult
    mutating func step(_ dt: Double) -> Double {
        guard dt.isFinite && dt > 0 else { return v }
        let n = max(1, Int((dt / Self.maxStep).rounded(.up)))
        let h = dt / Double(n)
        for _ in 0..<n {
            s += ((t - v) * k - s * d) * h
            v += s * h
        }
        return v
    }

    mutating func set(_ v: Double) {
        self.v = v
        t = v
        s = 0
    }
}
