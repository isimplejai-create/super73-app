import Foundation

/// The motor's lens rings and the level they show (app.js, `ringA`, `setLevel`, `preview`).
struct SceneRings {
    private var a = Spring(0, 90, 9), b = Spring(0, 130, 11), c = Spring(0, 70, 8)
    private var level: Int?
    /// The level whose colour is shown: the one in hand, or the bike's.
    private(set) var shown = 0

    var angles: (Double, Double, Double) { (a.v, b.v, c.v) }
    var isStill: Bool { a.isAtRest(3e-3) && b.isAtRest(3e-3) && c.isAtRest(3e-3) }

    /// `preview` is where the level control's jaws are. True when that made the rings click over.
    mutating func read(level: Int, preview: Double?) -> Bool {
        let now = min(4, max(0, level))
        // The first level is where the rings are, not a turn.
        if let before = self.level, before != now {
            a.t += 1.9
            b.t -= 2.7
            c.t += 1.256
        }
        self.level = now
        guard let hand = preview, hand.isFinite else {
            shown = now
            return false
        }
        let held = Int(hand.clamped(0, 4).rounded())
        guard held != shown else { return false }
        a.t += 0.35
        b.t -= 0.5
        shown = held
        return true
    }

    mutating func step(_ dt: Double) {
        a.step(dt)
        b.step(dt)
        c.step(dt)
    }

    mutating func jump() {
        a.set(a.t)
        b.set(b.t)
        c.set(c.t)
    }
}
