import Foundation

/// What letting go of the level slide asks for.
enum SlideEnd: Equatable {
    case none, up, down, needsHold
}

/// The level control's slide: one level per slide, and the step into +4 has to be held.
struct SlideRule {
    static let hold = 0.7  // seconds
    /// A stalled frame must not count as holding, so one tick is never worth more than this.
    private static let longestTick = 0.1
    private static let top = 4

    /// Where to draw the jaws, in levels. Nil when not dragging.
    private(set) var jaws: Double?
    /// 0 to 1.
    private(set) var holdProgress = 0.0
    private var level = 0

    mutating func begin(level: Int) {
        self.level = level
        jaws = Double(level)
        holdProgress = 0
    }

    mutating func drag(to position: Double) {
        guard jaws != nil else { return }
        let low = Double(max(0, level - 1)), high = Double(min(Self.top, level + 1))
        jaws = min(high, max(low, position))
    }

    mutating func tick(_ dt: Double) {
        guard let jaws = jaws, dt.isFinite, dt > 0 else { return }
        let part = min(dt, Self.longestTick) / Self.hold
        if level == Self.top - 1 && jaws > Double(level) + 0.5 {
            holdProgress = min(1, holdProgress + part)
        } else {
            holdProgress = max(0, holdProgress - 5 * part)
        }
    }

    /// Drops the slide if the bike's level is no longer the one it began from. The step is taken
    /// from the bike's level, so a slide drawn from 2 could otherwise send 3 to +4 with no hold.
    mutating func sync(level current: Int) {
        if current != level { cancel() }
    }

    /// `current` is the level the bike reports now, checked again here in case `sync` was not called.
    mutating func end(level current: Int) -> SlideEnd {
        sync(level: current)
        defer { cancel() }
        guard let jaws = jaws else { return .none }
        let moved = jaws - Double(level)
        if moved > 0.5 {
            return level == Self.top - 1 && holdProgress < 1 ? .needsHold : .up
        }
        return moved < -0.5 ? .down : .none
    }

    mutating func cancel() {
        jaws = nil
        holdProgress = 0
    }
}
