import Foundation

/// How often the drawing is made again.
enum FramePace: Equatable {
    /// Something moves: as fast as the screen can.
    case full
    /// Only the light on the wire and the waves in the battery number move. That needs no more, and saves the battery.
    case slow
    case stopped

    /// Frames a second. A screen that cannot do 120 gives what it has.
    var preferred: Float { self == .full ? 120 : 30 }
    var lowest: Float { self == .full ? 80 : 24 }
    var highest: Float { preferred }
}

/// Chooses the pace: fast at once, slow only after half a second in which nothing moved. A hand that trembles around
/// the limit of what counts as still would otherwise change the screen's rate many times a second.
struct FramePacer {
    private(set) var pace = FramePace.stopped
    private var stillFor = 0.0

    private static let patience = 0.5

    /// `dt` is the time since the last frame, 0 when it is not a frame that asks. True when the pace changed.
    mutating func update(visible: Bool, paused: Bool, still: Bool, dt: Double) -> Bool {
        let next: FramePace
        if !visible || paused {
            stillFor = 0
            next = .stopped
        } else {
            // One late frame says nothing about the time it missed.
            stillFor = still ? stillFor + min(dt, 0.05) : 0
            next = stillFor >= Self.patience ? .slow : .full
        }
        defer { pace = next }
        return next != pace
    }
}
