/// The controller's own rules for the drive-mode byte, one pass every 10 ms: the last five codes, each held 25 to 120 passes and the
/// last one 25. A lower limit counts at once, a higher one when the throttle has been closed for 20 passes and the motor's command has
/// run down, which is taken as 40 here. The wheelie assist arms on two codes of 2 to 11 in a row with the throttle closed, and sets
/// Full. After silence or a 1 it locks, and only a 0 with the throttle closed ends that.
struct LimitController {
    enum Assist { case idle, armed, locked }
    private(set) var current = 0, previous = 0, assist = Assist.idle
    private(set) var inForce = AmpLimit.full
    private(set) var wanted = AmpLimit.full
    /// Every knock that counted.
    private(set) var knocks: [Int] = []
    private var history: [Int] = [], age = 255, ageBefore = 255, closed = 0

    var version: Int { AmpLimit.version(inForce) }

    mutating func pass(byte: Int, isThrottleOpen: Bool) {
        closed = isThrottleOpen ? 0 : min(40, closed + 1)
        if byte != current {
            (previous, current, age) = (current, byte, 0)
        } else {
            age = min(255, age + 1)
        }
        if age == 0 {
            if !(25...120).contains(ageBefore) { history = [previous] }
            history = (history + [current]).suffix(5)
        }
        ageBefore = age
        if age == 25, history.count == 5, history[0] == 1, history[2] == 1, history[4] == 1, (3...7).contains(history[1]),
           history[3] == history[1] + 4 {
            wanted = 7 - history[1]
            knocks.append(wanted)
        }
        let isLive = age < 50 && (2...11).contains(current) && (2...11).contains(previous)
        switch assist {
        case .idle: if isLive && closed >= 20 { assist = .armed }
        case .armed: if !isLive { assist = .locked }
        case .locked: if closed >= 20 { assist = isLive ? .armed : current == 0 ? .idle : .locked }
        }
        if assist != .idle { (wanted, inForce) = (AmpLimit.full, AmpLimit.full) }
        if wanted <= inForce || closed == 40 { inForce = wanted }
    }
}
