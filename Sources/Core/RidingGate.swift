import Foundation

/// Decides when the calm riding screen shows. Quick to come on, slow to go off,
/// so a speed that flickers around the line does not make the screen flap.
/// No speed reading leaves the screen as it is.
struct RidingGate {
    static let on = 3.0  // mph
    static let holdOff = 3.0  // seconds

    private(set) var isRiding = false
    /// Somebody left it by hand. It stays away until the bike has stood, because the speed that kept it there may be wrong.
    private(set) var isLeft = false
    private var slowSince: Double?

    /// `now` is the caller's clock in seconds. `blocked`: something else owns the screen.
    mutating func update(mph: Double?, now: Double, blocked: Bool) {
        if isLeft {
            // The bike also stands while something else has the screen.
            if hasStood(mph, now) { isLeft = false }
            return
        }
        if blocked {
            isRiding = false
            slowSince = nil
            return
        }
        if let mph, mph > Self.on { isRiding = true }
        if hasStood(mph, now) { isRiding = false }
    }

    mutating func leave() {
        guard isRiding else { return }
        (isRiding, isLeft, slowSince) = (false, true, nil)
    }

    /// Every reading of the last three seconds was slow. No reading is not a slow one, so it breaks the "in a row".
    private mutating func hasStood(_ mph: Double?, _ now: Double) -> Bool {
        guard let mph, mph <= Self.on else {
            slowSince = nil
            return false
        }
        // A clock that went backwards restarts the count; otherwise it could stay on for hours.
        guard let since = slowSince, now >= since else {
            slowSince = now
            return false
        }
        guard now - since >= Self.holdOff else { return false }
        slowSince = nil
        return true
    }
}
