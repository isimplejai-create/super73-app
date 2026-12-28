import Foundation

/// A ride that nobody ends keeps GPS on, also with the phone locked. So it ends by itself, 24 hours after the bike was last
/// ridden, with the numbers it had then: what a car or a charger did to the phone since is not part of it.
struct ForgottenRide: Codable {
    static let longest = 24 * 3600.0
    static let words = "This ride ended by itself after 24 hours without riding."
    /// Seconds between two times this is saved while riding.
    private static let saveEvery = 30.0
    /// Without the bike's Bluetooth, GPS says that it is ridden only if it was ridden less than this many seconds ago. A link that is
    /// lost on the way must not cost the rest of the ride, and a car later in the day is not the bike.
    static let pause = 600.0

    /// The ride as it was when the bike was last ridden. Its end is that moment.
    private var last: Trip
    /// The same moment on the clock that counts since the phone was switched on. Nobody can set that one.
    private var sinceBoot: Double
    /// The bike was connected during this ride, so a phone that moves without it is not on the bike.
    private var hasBike = false
    /// The bike itself has said more than 3 mph in this ride, so it can, and its 0 is a 0. How the display tells its speed was never
    /// checked on a bike. Nil in what an older version of the app saved.
    private var hasBikeSpeed: Bool?

    // The same moment on the app's clock, which begins again with each start of the app, so it is not saved.
    private var since = 0.0
    private var savedAt = -Double.infinity
    private var hasNews = false

    private enum CodingKeys: CodingKey { case last, sinceBoot, hasBike, hasBikeSpeed }

    /// A new ride counts from its start.
    init(_ ride: Trip, now: Double, wall: Date, sinceBoot: Double) {
        (last, self.sinceBoot, since) = (ride, sinceBoot, now)
        last.end = wall
    }

    /// A ride from an earlier start of the app. If nothing was kept for it, nobody knows when it was last ridden, and it counts
    /// from now.
    init(_ ride: Trip, saved: Data?, now: Double, wall: Date, sinceBoot: Double) {
        self.init(ride, now: now, wall: wall, sinceBoot: sinceBoot)
        guard let kept = saved.flatMap({ try? JSONDecoder().decode(ForgottenRide.self, from: $0) }), kept.last.id == ride.id,
              let at = kept.last.end else { return }
        self = kept
        let wallGone = wall.timeIntervalSince(at), gone = sinceBoot - kept.sinceBoot
        // The phone has been on for longer than the wall clock says it has been: it was not switched off, and its own count is
        // right even if the wall clock was set. Otherwise only the wall clock knows.
        since = now - (gone >= 0 && sinceBoot >= wallGone ? gone : max(0, wallGone))
    }

    /// Call it once a second and with every speed. `bikeMph` is the bike's own speed. `isBusy`: the wheelie assist or a lock code runs.
    /// Gives back the ended ride when it is over.
    mutating func update(_ ride: Trip, now: Double, wall: Date, sinceBoot: Double, isLinked: Bool, bikeMph: Double?, gpsMph: Double?,
                         isBusy: Bool) -> Trip? {
        if isLinked && !hasBike { (hasBike, hasNews) = (true, true) }
        if isLinked, let bikeMph, bikeMph > RidingGate.on { hasBikeSpeed = true }
        if let mph = speed(now, isLinked, bikeMph, gpsMph), mph > RidingGate.on {
            (last, self.sinceBoot, since) = (ride, sinceBoot, now)
            last.end = wall
            hasNews = true
            return nil
        }
        guard !isBusy, now - since >= Self.longest else { return nil }
        var over = last
        // The wall clock can have been set back during the ride.
        over.end = max(over.start, over.end ?? over.start)
        return over
    }

    /// The one that says whether the bike is ridden.
    private func speed(_ now: Double, _ isLinked: Bool, _ bikeMph: Double?, _ gpsMph: Double?) -> Double? {
        // A connected phone is on the bike. Until the bike's own speed has been right once, both count.
        if isLinked { return hasBikeSpeed == true ? bikeMph ?? gpsMph : [bikeMph, gpsMph].compactMap { $0 }.max() }
        return !hasBike || now - since < Self.pause ? gpsMph : nil
    }

    /// There is something to save, and the last time is long enough ago. Remembers it.
    mutating func isDue(now: Double) -> Bool {
        guard hasNews, now - savedAt >= Self.saveEvery else { return false }
        (hasNews, savedAt) = (false, now)
        return true
    }
}
