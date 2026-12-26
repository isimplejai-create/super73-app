import Foundation

/// Decides when the calm riding screen shows. Quick to come on, slow to go off,
/// so a speed that flickers around the line does not make the screen flap.
/// No speed reading leaves the screen as it is.
struct RidingGate {
    static let on = 3.0  // mph
    static let holdOff = 3.0  // seconds

    private(set) var isRiding = false
    private var slowSince: Double?

    /// `now` is the caller's clock in seconds. `blocked`: something else owns the screen.
    mutating func update(mph: Double?, now: Double, blocked: Bool) {
        if blocked {
            isRiding = false
            slowSince = nil
            return
        }
        guard let mph = mph else {
            // Silence is not a slow reading, so it breaks the "in a row".
            slowSince = nil
            return
        }
        if mph > Self.on {
            isRiding = true
            slowSince = nil
        } else if isRiding {
            // A clock that went backwards restarts the count; otherwise it could stay on for hours.
            guard let since = slowSince, now >= since else {
                slowSince = now
                return
            }
            if now - since >= Self.holdOff {
                isRiding = false
                slowSince = nil
            }
        }
    }
}
