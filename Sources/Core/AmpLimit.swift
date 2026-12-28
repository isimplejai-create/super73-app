import Foundation

/// The most battery amps that the bike may take. The controller holds the limit, from firmware r350 on. It says the one in force in
/// its version number: 350 is Full, 351 is 30 A, and so on to 354 for 10 A. That number is the only thing the slider believes.
enum AmpLimit {
    /// Nil is "Full": no limit.
    static let steps: [Int?] = [10, 15, 20, 30, nil]
    static let full = 4
    static func name(_ step: Int?) -> String { step.map(String.init) ?? "Full" }
    /// In a sentence.
    static func words(_ step: Int) -> String { steps[step].map { "\($0)\u{00A0}A" } ?? "Full" }

    static let supported = Set(350...354)
    static func version(_ step: Int) -> Int { 354 - step }
    static func step(version: Int?) -> Int? { version.flatMap { supported.contains($0) ? 354 - $0 : nil } }
    /// The X of the knock 1, X, 1, X + 4, 1 (`LimitKnock`).
    static func code(_ step: Int) -> Int { 7 - step }
    /// All five numbers are one firmware, so that is what the rider reads.
    static func firmware(_ version: Int) -> Int { supported.contains(version) ? 350 : version }

    /// How the slider looks.
    struct State: Equatable {
        /// False is grey: it does not move and sends nothing.
        var isOn = false
        /// The step in force, as the bike said it.
        var step = AmpLimit.full
        /// The step that was asked for and is not in force yet.
        var wanted: Int?
        var note = AmpLimit.unread
        /// False when the bike may have another limit than the one shown, or may have missed the one that waits. Then every step can be
        /// chosen, also one that is there already.
        var isSure = true

        /// Where a choice counts from: what is there already need not be sent. Nil when every step is a new one.
        var chosen: Int? { isSure ? wanted ?? step : nil }
    }

    static let needsFirmware = "Needs new bike firmware. No limit is on."
    static let unread = "Can't confirm a limit. No version read yet."
    static let assistRuns = "Off while the wheelie assist is on."
    static let assistLost = "Off. First tap STOP on the Wheelie screen."
    static let lockRuns = "Off while the lock code is sent."
    /// The app cannot see the throttle, so it does not tell anybody to close it.
    static let waits = "Waiting for a closed throttle and still pedals."
    static let armed = "Amp limit: Full while armed."

    static func state(_ status: LimitKnock.Status) -> State {
        switch status {
        case .unread: return State()
        case .unsupported: return State(note: needsFirmware)
        case .assist: return State(note: assistRuns)
        case .assistLost: return State(note: assistLost)
        case let .lock(step): return State(step: step, note: lockRuns)
        case let .on(step): return State(isOn: true, step: step, note: step == full ? "Full. No limit is on." : "On. The bike says \(words(step)).")
        case let .sending(step, wanted): return State(isOn: true, step: step, wanted: wanted, note: "Sending.")
        case let .waiting(step, wanted): return State(isOn: true, step: step, wanted: wanted, note: "Waiting for the bike.")
        case let .throttle(step, wanted): return State(isOn: true, step: step, wanted: wanted, note: waits, isSure: false)
        case let .unconfirmed(step): return State(isOn: true, step: step, note: "Can't confirm. The bike may still be on \(words(step)).", isSure: false)
        }
    }
}
