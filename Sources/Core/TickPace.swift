import Foundation

/// Thins the ticks in the hand out to about 30 a second, evenly. A wheel that is flicked hard passes 200 spokes a second,
/// and a motor that is asked for that many only hums. A slow wheel ticks once for every spoke.
struct TickPace {
    /// Half a frame less than a thirtieth of a second, so that a frame that is a little early still counts.
    private static let least = 1.0 / 30 - 0.004
    /// After this long nobody waits for an owed tick any more.
    private static let late = 0.1

    private var last = -Double.infinity
    /// A spoke went by too soon after the last tick. It gets its own as soon as there is room, or a wheel just above
    /// 30 spokes a second would tick only for every other one.
    private var isOwed = false

    /// Something went by. True when it ticks now.
    mutating func heard(at now: Double) -> Bool {
        guard now - last >= Self.least else {
            isOwed = true
            return false
        }
        last = now
        isOwed = false
        return true
    }

    /// Asked once a frame. True when a tick that is owed comes now.
    mutating func isDue(at now: Double) -> Bool {
        guard isOwed, now - last >= Self.least else { return false }
        isOwed = false
        guard now - last < Self.late else { return false }
        last = now
        return true
    }
}
