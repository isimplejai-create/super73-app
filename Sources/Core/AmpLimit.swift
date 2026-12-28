import Foundation

/// The slider for the most battery amps. No firmware can do it yet, so it is grey and sends nothing. This is the one place
/// that says so; a firmware with the limit is switched on here by its number.
enum AmpLimit {
    struct State: Equatable {
        var isOn: Bool
        /// Why it is grey.
        var note: String?
    }

    /// Nil is "Full": no limit.
    static let steps: [Int?] = [10, 15, 20, 30, nil]
    static func name(_ step: Int?) -> String { step.map(String.init) ?? "Full" }

    static let supported: Set<Int> = []
    static let needsFirmware = "Needs new bike firmware. The bike gives full power."
    static let assistRuns = "Off while the wheelie assist runs."

    /// `version`: the controller's build number as the bike reported it on this connection. Nil when it has not.
    static func state(version: Int?, isAssistActive: Bool, supported: Set<Int> = supported) -> State {
        guard let version, supported.contains(version) else { return State(isOn: false, note: needsFirmware) }
        return isAssistActive ? State(isOn: false, note: assistRuns) : State(isOn: true, note: nil)
    }
}
