import Foundation

/// When the riding page with the map shows. By itself it comes and goes exactly as the riding screen did, because it asks
/// the same `RideWatch`. Somebody who opened it, or set a destination, keeps it.
struct RoadPageRule {
    private(set) var isOpen = false
    /// Holding the page does not count now, so "Back to the bike" has to be there.
    private(set) var showsBack = false
    /// The bike stands, so there may be something to look for and to choose.
    private(set) var isParked = false

    /// It does not go by itself.
    private var stays = false
    private var wasLeft = false
    /// Moving or not, also without the bike's Bluetooth.
    private var motion = RidingGate()

    /// One tap on "Map". Call `update` after it: it closes again if the wheelie screen is open.
    mutating func open() { (isOpen, stays) = (true, true) }

    /// One tap on "Back to the bike".
    mutating func leave() { (isOpen, stays, showsBack, isParked) = (false, false, false, false) }

    /// Call it after every `RideWatch.update`, with what that says. `isBlocked`: the wheelie screen is open or the assist runs.
    mutating func update(now: Double, mph: Double?, isRiding: Bool, isLeft: Bool, hasDestination: Bool, isBlocked: Bool) {
        // No speed for so long that the watch gave up: nobody knows that it moves.
        motion.update(mph: mph, now: now, blocked: mph == nil && !isRiding)
        // Somebody held the page for a second. That counts once, or the page could not be opened again before the next stop.
        let isHeld = isLeft && !wasLeft
        wasLeft = isLeft
        if isBlocked || isHeld { return leave() }
        if isRiding { isOpen = true }
        // Also when it is reached or put away: the page must not go while somebody is choosing the next one.
        if isOpen && hasDestination { stays = true }
        if !isRiding && !stays { isOpen = false }
        showsBack = isOpen && !isRiding
        isParked = isOpen && !motion.isRiding
    }
}
