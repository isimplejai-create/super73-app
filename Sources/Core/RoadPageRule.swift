import Foundation

/// When the riding page with the map shows. By itself it comes and goes exactly as the riding screen did, because it asks
/// the same `RideWatch`. Somebody who opened it, or set a destination, keeps it.
struct RoadPageRule {
    private(set) var isOpen = false
    /// Holding the page does not count now, so "Back to the bike" has to be there.
    private(set) var showsBack = false
    /// The bike stands, so there may be something to look for and to choose.
    private(set) var isParked = false
    /// The same for a search, and for all that belongs to the way: here one fast reading alone is not riding, because GPS jumps, and
    /// typed words would be gone. It takes a second one, right after it.
    private(set) var isStill = false

    /// What the page needs to know. Apart from the rule itself, which counts seconds and so changes all the time.
    struct Shown: Equatable {
        var isOpen = false, showsBack = false, isParked = false
    }
    var shown: Shown { Shown(isOpen: isOpen, showsBack: showsBack, isParked: isParked) }

    /// Seconds that the screen stays on after the bike has last moved.
    static let awake = 300.0
    /// The phone's screen stays on: the page is there, and the bike moves or did a moment ago, as at a red light. Then the phone's
    /// own timer counts, or a page that somebody opened and forgot would keep the screen on until the battery is empty.
    private(set) var keepsAwake = false
    /// When the bike last moved while the page was there.
    private var movedAt: Double?

    /// It does not go by itself.
    private var stays = false
    private var wasLeft = false
    /// Moving or not, also without the bike's Bluetooth.
    private var motion = RidingGate()
    /// Seconds between two fast readings that are riding.
    static let sure = 1.0
    /// When the first of the fast readings in a row was measured.
    private var fastSince: Double?
    private var isSure = false

    /// One tap on "Map". Call `update` after it: it closes again if the wheelie screen is open.
    mutating func open() { (isOpen, stays) = (true, true) }

    /// One tap on "Back to the bike".
    mutating func leave() {
        (isOpen, stays, showsBack, isParked, isStill) = (false, false, false, false, false)
        (movedAt, keepsAwake) = (nil, false)
    }

    /// Call it after every `RideWatch.update`, with what that says. `readAt`: when `mph` was measured, because one reading is looked at
    /// more than once. `isBlocked`: the wheelie screen is open or the assist runs. `isSending`: the amp limit is on its way, and the page
    /// does not go by itself meanwhile.
    mutating func update(now: Double, mph: Double?, readAt: Double? = nil, isRiding: Bool, isLeft: Bool, hasDestination: Bool, isBlocked: Bool,
                         isSending: Bool = false) {
        // No speed for so long that the watch gave up: nobody knows that it moves.
        motion.update(mph: mph, now: now, blocked: mph == nil && !isRiding)
        if let mph, mph > RidingGate.on {
            let at = readAt ?? now
            if let since = fastSince, at >= since { isSure = isSure || at - since >= Self.sure - 1e-6 } else { fastSince = at }
        } else {
            fastSince = nil
        }
        // It stands again when the page says so, after three slow seconds.
        if !motion.isRiding { isSure = false }
        // Somebody held the page for a second. That counts once, or the page could not be opened again before the next stop.
        let isHeld = isLeft && !wasLeft
        wasLeft = isLeft
        if isBlocked || isHeld { return leave() }
        if isRiding { isOpen = true }
        // Also when it is reached or put away: the page must not go while somebody is choosing the next one.
        if isOpen && hasDestination { stays = true }
        if !isRiding && !stays && !isSending { isOpen = false }
        showsBack = isOpen && !isRiding
        isParked = isOpen && !motion.isRiding
        isStill = isOpen && !isSure
        if !isOpen { movedAt = nil } else if !isParked { movedAt = now }
        // The clock never goes back. If it did, the wait would begin again.
        if let at = movedAt, now < at { movedAt = now }
        keepsAwake = movedAt.map { now - $0 < Self.awake } ?? false
    }
}
