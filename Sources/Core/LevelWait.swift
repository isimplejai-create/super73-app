import Foundation

/// Holds the jaws at the level just asked for, until the bike answers. Without it they would spring back for the moment
/// that the answer takes. The number on the screen is always the level the bike reports, never this.
struct LevelWait {
    static let longest = 2.0

    private var asked: (to: Int, from: Int, t: Double)?

    mutating func ask(_ level: Int, from: Int, now: Double) { asked = (level, from, now) }

    /// The bike reported a level: true if it is the one that was asked for. The one it had before may simply be the last
    /// report from before the change.
    @discardableResult
    mutating func reported(_ level: Int) -> Bool {
        guard let a = asked, level != a.from else { return false }
        asked = nil
        return level == a.to
    }

    mutating func refused() { asked = nil }

    func jaws(level: Int?, now: Double) -> Int? {
        guard let level = level else { return nil }
        guard let a = asked, a.from == level, now - a.t < Self.longest else { return level }
        return a.to
    }
}
