import Foundation

/// How often the drawing is made again.
enum FramePace: Equatable {
    /// Something moves: as fast as the screen can.
    case full
    /// Only the light on the wire and the waves in the battery number move. That needs no more, and saves the battery.
    case slow
    case stopped

    static func choose(visible: Bool, paused: Bool, still: Bool) -> FramePace {
        guard visible && !paused else { return .stopped }
        return still ? .slow : .full
    }

    /// Frames a second. A screen that cannot do 120 gives what it has.
    var preferred: Float { self == .full ? 120 : 30 }
    var lowest: Float { self == .full ? 80 : 24 }
    var highest: Float { preferred }
}
