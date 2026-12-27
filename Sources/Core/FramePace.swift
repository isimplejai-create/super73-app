import Foundation

/// How often the drawing is made again.
enum FramePace: Equatable {
    /// Something moves: as fast as the screen can, and as the phone may.
    case full
    /// Only the light on the wire and the waves in the battery number move. That needs no more, and saves the battery.
    case slow
    /// Nothing moves. The display link stands, and a timer looks four times a second whether that is still so. Touches and
    /// news from the app do not wait for it. The phone's tilt does, because it has to be asked for: that is why this is
    /// not a full stop, and why nothing that was forgotten could stop the drawing for good.
    case idle
    case stopped

    /// Seconds between two looks.
    static let idleStep = 0.25

    /// Frames a second. A screen that cannot do 120 gives what it has.
    struct Rates: Equatable { var lowest, highest: Float }

    /// Nil where the display link stands.
    func rates(_ limit: DrawLimit, isTouched: Bool) -> Rates? {
        let most: Double
        switch self {
        case .full: most = isTouched ? limit.touchRate : limit.rate
        case .slow: most = min(30, limit.rate)
        case .idle, .stopped: return nil
        }
        return Rates(lowest: Float((most * 2 / 3).rounded()), highest: Float(most))
    }
}

/// Chooses the pace: fast at once, slower only after half a second in which nothing moved. A hand that trembles around
/// the limit of what counts as still would otherwise change the screen's rate many times a second.
struct FramePacer {
    private(set) var pace = FramePace.stopped
    private var stillFor = 0.0

    private static let patience = 0.5

    /// `still`: nothing moves except perhaps light. `flows`: light does. `dt` is the time since the last frame, 0 when it
    /// is not a frame that asks. True when the pace changed.
    mutating func update(visible: Bool, paused: Bool, still: Bool, flows: Bool, dt: Double) -> Bool {
        let next: FramePace
        if !visible || paused {
            stillFor = 0
            next = .stopped
        } else {
            // One late frame says nothing about the time it missed.
            stillFor = still ? stillFor + min(dt, 0.05) : 0
            next = stillFor < Self.patience ? .full : flows ? .slow : .idle
        }
        defer { pace = next }
        return next != pace
    }
}
