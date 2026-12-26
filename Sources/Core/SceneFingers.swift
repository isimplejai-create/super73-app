import Foundation

/// A finger on the drawing, in points from the top left.
struct SceneTouch {
    enum Phase { case began, moved, ended, cancelled }
    var phase: Phase
    /// The same number from `began` to `ended`, different for fingers that are down together.
    var id: Int
    var x, y: Double
}

/// Follows the fingers on the drawing and says what they did (app.js, `down`, `move`, `up`).
/// It knows nothing of the bike: the engine tells it what the first finger took hold of.
struct SceneFingers {
    enum Grip {
        case orbit, blade
        /// Round a middle on the screen, from an angle there.
        case wheel(x: Double, y: Double, angle: Double)
    }
    enum Start { case first, pinch, ignored }
    /// Distances in points, speeds in points or radians per second. A speed is nil when no time has passed since the last.
    enum Move {
        case none
        case orbit(SIMD2<Double>, speed: SIMD2<Double>?)
        case wheel(Double, speed: Double?)
        case blade(Double)
        /// How much wider than at the start: 0 is the same, 1 is twice.
        case pinch(Double)
    }
    enum Lift {
        case none
        /// `threw` is false for a finger that stood still before it lifted, or that the system took away.
        case released(threw: Bool, tap: (x: Double, y: Double)?)
        case pinch(cancelled: Bool)
    }

    private struct Finger {
        var x, y: Double
        let x0, y0: Double
    }
    private enum Gesture {
        case none, ignored
        case one(Grip)
        case pinch(Int, Int, distance: Double)
    }

    /// Seconds without a move after which a finger counts as standing still.
    private static let stopped = 0.1
    /// Points a finger may slip and still be a tap.
    private static let slip = 9.0

    private var down: [Int: Finger] = [:]
    private var gesture = Gesture.none
    private var furthest = 0.0
    /// Seconds since the finger last moved, and how far it has moved in a frame that is not over yet.
    private var quiet = 0.0
    private var unmeasured = SIMD2<Double>(0, 0)

    var isEmpty: Bool { down.isEmpty }

    var holdsBike: Bool {
        if case .one(.orbit) = gesture { return true }
        return false
    }

    var holdsWheel: Bool {
        if case .one(.wheel) = gesture { return true }
        return false
    }

    /// Time passes only here, once per frame.
    mutating func wait(_ dt: Double) { quiet += dt }

    /// Whatever is down now does nothing more until it lifts.
    mutating func ignore() { gesture = down.isEmpty ? .none : .ignored }

    mutating func began(_ e: SceneTouch) -> Start {
        down[e.id] = Finger(x: e.x, y: e.y, x0: e.x, y0: e.y)
        if down.count == 2, let (other, b) = down.first(where: { $0.key != e.id }) {
            gesture = .pinch(e.id, other, distance: max(1, hypot(e.x - b.x, e.y - b.y)))
            return .pinch
        }
        // A third finger changes nothing.
        guard down.count == 1 else { return .ignored }
        gesture = .ignored
        furthest = 0
        quiet = 0
        unmeasured = SIMD2(0, 0)
        return .first
    }

    /// What the first finger has hold of.
    mutating func hold(_ grip: Grip) { gesture = .one(grip) }

    mutating func moved(_ e: SceneTouch) -> Move {
        guard var finger = down[e.id] else { return .none }
        let d = SIMD2(e.x - finger.x, e.y - finger.y)
        finger.x = e.x
        finger.y = e.y
        down[e.id] = finger
        switch gesture {
        case .none, .ignored:
            return .none
        case let .pinch(a, b, distance):
            guard e.id == a || e.id == b, let p = down[a], let q = down[b] else { return .none }
            return .pinch(hypot(p.x - q.x, p.y - q.y) / distance - 1)
        case let .one(grip):
            furthest = max(furthest, hypot(e.x - finger.x0, e.y - finger.y0))
            switch grip {
            case .blade:
                return .blade(d.y)
            case .orbit:
                return .orbit(d, speed: speed(d))
            case let .wheel(x, y, before):
                let angle = atan2(e.y - y, e.x - x)
                let turned = (angle - before).halfTurn
                gesture = .one(.wheel(x: x, y: y, angle: angle))
                return .wheel(turned, speed: speed(SIMD2(turned, 0))?.x)
            }
        }
    }

    /// Speed over the frames since the last move. Nil for a second move within one frame, which is counted with the next.
    private mutating func speed(_ d: SIMD2<Double>) -> SIMD2<Double>? {
        unmeasured += d
        guard quiet > 0 else { return nil }
        let speed = unmeasured / max(0.004, quiet)
        quiet = 0
        unmeasured = SIMD2(0, 0)
        return speed
    }

    mutating func lifted(_ e: SceneTouch) -> Lift {
        guard let finger = down.removeValue(forKey: e.id) else { return .none }
        defer { if down.isEmpty { gesture = .none } }
        let cancelled = e.phase == .cancelled
        switch gesture {
        case .none, .ignored:
            return .none
        case let .pinch(a, b, _):
            guard e.id == a || e.id == b else { return .none }
            gesture = .ignored
            return .pinch(cancelled: cancelled)
        case .one:
            let slipped = max(furthest, hypot(e.x - finger.x0, e.y - finger.y0))
            let isTap = !cancelled && slipped < Self.slip
            return .released(threw: !cancelled && quiet <= Self.stopped, tap: isTap ? (x: finger.x, y: finger.y) : nil)
        }
    }
}

extension Double {
    /// The same angle between -half and +half a turn.
    var halfTurn: Double {
        let r = truncatingRemainder(dividingBy: 2 * .pi)
        return r > .pi ? r - 2 * .pi : r < -.pi ? r + 2 * .pi : r
    }
}
