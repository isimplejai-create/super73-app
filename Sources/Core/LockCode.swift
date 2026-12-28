import Foundation

// The park lock and the 20 mph cap. The controller has no command for them: it watches the assist levels and acts on
// certain ones in a row. This file decides which level is sent, when, and when no more is sent. It sends nothing itself.

/// What some levels in a row do.
enum LevelCode { case unlock, cap, lock }

/// The last four levels that differ, which is what the controller goes by.
private struct CodeWatch {
    /// Oldest first. Nil is a level from before the app was there: it can have been any.
    private var last: [Int?] = [nil, nil, nil, nil]

    mutating func note(_ level: Int) {
        guard last[3] != level else { return }
        last.removeFirst()
        last.append(level)
    }

    var isUnlock: Bool { last == [3, 2, 3, 4] }
    var isCap: Bool { last == Self.cap }
    /// Also when what is not known could make it one.
    var mayBeCap: Bool { zip(last, Self.cap).allSatisfy { $0 == nil || $0 == $1 } }
    private static let cap: [Int?] = [1, 2, 1, 0]
}

/// Sends one of the codes, a level at a time, and stops at the first sign that it should not. Time comes from outside.
/// Every run ends at level 0, because the lock is checked there, and because from +2 a later +3 and +4 could complete a code.
struct LockCode {
    /// Named by the state it leaves, because the bike reports neither the lock nor the cap.
    enum Goal: CaseIterable { case unlock, unlockCapped, lock }

    /// What became of one level.
    enum Answer: Equatable { case confirmed, failed, noAnswer, notSent }

    enum Order: Equatable { case send(Int), over(Report) }

    /// What the app knows about the bike apart from its readings.
    struct Bike: Equatable {
        enum Version { case unread, accepted, other }
        var isReady = false
        /// The display's build.
        var build: String?
        var version = Version.unread
        var isAssistActive = false
        var isWheelieOpen = false
        /// A level that has no answer yet. While a code runs that is its own.
        var isLevelOpen = false
    }

    enum SpeedSource: CaseIterable { case gps, display }

    // Seconds, unless they say something else.
    /// From one level to the next. People do it at half a second to a second.
    static let pace = 0.5
    /// After the last answer. AssistStepper asks for the same.
    static let gap = 0.2
    /// From the last moment at level 0 to the +3 of the unlock code. 0 to +4 in less than 4 s would lock the bike.
    static let clearOfZero = 5.0
    /// At level 0 before the climb that locks.
    static let stay = 1.0
    /// The controller allows 4 for the climb. Counted from before +1 is sent until +4 is confirmed.
    static let climb = 3.5
    /// An older reading does not count.
    static let fresh = 3.0
    static let still = 3.0
    static let slow = 1.0  // mph
    /// The report from before a step can come after its answer. One that is still there after this is the display's button.
    static let doubt = 0.5
    /// A start is allowed up to here, because the headlight and the electronics take some. Milliamps.
    static let mostAtStart = 1000
    /// More than at the start by this much, and somebody opened the throttle.
    static let rise = 400
    /// So often is a level tried that the link had no turn for, and so many refusals or old levels are taken on the way down.
    static let tries = 3

    private enum Step: Equatable { case level(Int), clear, stay, climb(Int) }

    private struct Run {
        let goal: Goal
        var steps: ArraySlice<Step>
        /// The one that was sent last.
        var last: Step?
        /// Sent, and not answered.
        var open: Int?
        /// Where the bike is and where it was before that, as far as this run brought it there.
        var at: Int
        var was: Int?
        let started: Double
        var sentAt = -Double.infinity
        var overAt = -Double.infinity
        var climbBegan: Double?
        var doubtSince: Double?
        var watch: CodeWatch
        var levels: [Int] = []
        var codes: Set<LevelCode> = []
        var mayBeCapped = false
        var unanswered: Int?
        /// The last write ended with an error. If the link was on its way out, the level can have arrived all the same.
        var unsure: Int?
        /// The bike says that it is where the app just left, so its word and its answer do not agree.
        var isDisputed = false
        /// Milliamps that the battery gave at the start.
        let given: Int
        /// No level can have reached the bike.
        var isUntouched = true
        var stop: Stop?
        /// Not even the way down is sent any more.
        var isSilent = false
        /// On the way down: errors, and levels that came back.
        var misses = 0
        /// How often in a row the link had no turn for a level of the code.
        var waits = 0

        /// All of the code is sent, and only the way down is left.
        var isCodeDone: Bool {
            switch goal {
            case .unlock: return codes.contains(.unlock)
            case .unlockCapped: return codes.contains(.cap)
            case .lock: return codes.contains(.lock)
            }
        }

        mutating func arrived(at level: Int) {
            guard level != at else { return }
            was = at
            at = level
            note(level)
        }

        private mutating func note(_ level: Int) {
            watch.note(level)
            if watch.isUnlock {
                codes.insert(.unlock)
                mayBeCapped = false   // the unlock code lifts it
            } else if watch.isCap && goal == .unlockCapped && codes.contains(.unlock) && stop == nil {
                codes.insert(.cap)
            } else if watch.mayBeCap {
                mayBeCapped = true
            }
        }
    }

    private var run: Run?
    private var bike = Bike()
    /// The level the bike reports. Nil without a connection.
    private(set) var level: Int? { didSet { if let level { lastLevel = level } } }
    /// The same, kept when the connection ends.
    private var lastLevel: Int?
    private var watch = CodeWatch()
    private var zeroAt: Double?
    private var changedAt = -Double.infinity
    private var speeds: [SpeedSource: Double] = [:]
    private var fastAt = -Double.infinity
    /// Since when every reading was slow, with no hole between them.
    private var slowSince: Double?
    private var amps: (mA: Int, t: Double)?

    var isRunning: Bool { run != nil }

    // MARK: - What is heard

    mutating func link(_ bike: Bike, now: Double) {
        self.bike = bike
        guard !bike.isReady else { return }
        level = nil
        watch = CodeWatch()
        zeroAt = nil
        amps = nil
        speeds[.display] = nil
    }

    mutating func speed(mph: Double, from source: SpeedSource, at t: Double) {
        guard mph < Self.slow else {   // also for what is not a number
            fastAt = max(fastAt, t)
            slowSince = nil
            speeds[source] = max(speeds[source] ?? t, t)
            return
        }
        let last = speeds.values.max()
        if slowSince == nil || last.map({ t - $0 >= Self.fresh }) ?? true { slowSince = t }
        speeds[source] = max(speeds[source] ?? t, t)
    }

    mutating func battery(mA: Int, at t: Double) { amps = (mA, t) }

    /// Every level the bike reports, also between runs.
    mutating func reported(_ new: Int?, now: Double) {
        guard let new else {
            level = nil
            return
        }
        // At 0, or left it since the last report. Before the first one it can have been there as well.
        if new == 0 || level == 0 || level == nil { zeroAt = now }
        if new != level { changedAt = now }
        level = new
        watch.note(new)
        guard var r = run else { return }
        defer { run = r }
        if let target = r.open {
            if new == r.unsure, new != r.at {
                r.arrived(at: new)
                r.unsure = nil
            } else if new != target && new != r.at { change(&r, to: new) }
        } else if new == r.at {
            r.doubtSince = nil
        } else if new == r.unsure {
            // Refused, and taken all the same.
            r.arrived(at: new)
            r.unsure = nil
            r.doubtSince = nil
        } else if new == r.was {
            r.doubtSince = r.doubtSince ?? now
        } else {
            // The level that was in doubt was real, or this one could not be next to it.
            if r.doubtSince != nil, let was = r.was { r.arrived(at: was) }
            change(&r, to: new)
        }
    }

    /// Somebody uses the display's buttons, or an old report came late and stays. The app takes the level down from there. If
    /// a new level comes on the way down, it leaves it to the person. If it is only the one that the app just left, it goes on,
    /// but not for ever: the bike must not stay at +4 because of one old report.
    private func change(_ r: inout Run, to level: Int) {
        let isBack = level == r.was
        if r.stop != nil || r.isCodeDone {
            if isBack { miss(&r) } else if r.stop != nil { r.isSilent = true }
        }
        if r.stop == nil { r.stop = .changed }
        r.isDisputed = isBack
        r.doubtSince = nil
        r.arrived(at: level)
    }

    private func miss(_ r: inout Run) {
        r.misses += 1
        if r.misses >= Self.tries { r.isSilent = true }
    }

    // MARK: - May it start

    /// Every reason why not, the first one first. While nothing is connected the others mean nothing.
    func blocks(_ now: Double) -> [Block] {
        if !bike.isReady { return [.notConnected] }
        guard let build = bike.build else { return [.displayUnread] }
        guard build == "221122" else { return [.display(build)] }
        var all: [Block] = []
        switch bike.version {
        case .unread: all.append(.versionUnread)
        case .other: all.append(.version)
        case .accepted: break
        }
        if level == nil { all.append(.level) }
        if bike.isAssistActive { all.append(.assist) }
        if bike.isWheelieOpen { all.append(.wheelieOpen) }
        if bike.isLevelOpen { all.append(.levelOpen) }
        if !isFresh(speeds.values.max(), now) {
            all.append(.speedUnknown)
        } else if isFresh(fastAt, now) {
            all.append(.moving)
        } else if slowSince.map({ now - $0 < Self.still }) ?? true {
            all.append(.settling)
        }
        if let amps, isFresh(amps.t, now) {
            // Exactly 0 is what the bike sends under 0.3 A. Giving is negative.
            if amps.mA > 0 {
                all.append(.charging)
            } else if let run {
                if -amps.mA - run.given >= Self.rise { all.append(.rise) }
            } else if -amps.mA > Self.mostAtStart {
                all.append(.power)
            }
        } else {
            all.append(.batteryUnknown)
        }
        return all
    }

    private func isFresh(_ t: Double?, _ now: Double) -> Bool { t.map { now - $0 < Self.fresh } ?? false }

    /// False when it may not, or when one runs already.
    mutating func start(_ goal: Goal, now: Double) -> Bool {
        guard run == nil, blocks(now).isEmpty, let level, let amps else { return false }
        run = Run(goal: goal, steps: Self.steps(goal, from: level)[...], at: level, started: now, sentAt: changedAt, watch: watch,
                  given: -amps.mA)
        return true
    }

    private static func steps(_ goal: Goal, from: Int) -> [Step] {
        func way(to: Int) -> [Step] { stride(from: from, to: to, by: from < to ? 1 : -1).dropFirst().map { .level($0) }
            + (from == to ? [] : [.level(to)]) }
        let unlock = way(to: 2) + [.clear] + [3, 2, 3, 4, 3, 2, 1, 0].map { .level($0) }
        switch goal {
        case .unlock: return unlock
        case .unlockCapped: return unlock + [1, 2, 1, 0].map { .level($0) }
        case .lock: return way(to: 0) + [.stay] + (1...4).map { .climb($0) } + [3, 2, 1, 0].map { .level($0) }
        }
    }

    // MARK: - Running

    /// The person, or the app that goes to the back. When all of the code is sent the rest is the way down anyway.
    mutating func stop(_ why: Stop) {
        guard run?.stop == nil, run?.isCodeDone == false else { return }
        run?.stop = why
    }

    /// `took` is how long the write itself took. The link can have waited for its turn before it, and the next level keeps its
    /// distance from the real write.
    mutating func written(_ answer: Answer, now: Double, took: Double) {
        guard var r = run, let target = r.open else { return }
        r.open = nil
        r.overAt = now
        r.sentAt = max(r.sentAt, now - max(0, took))
        if answer != .notSent { r.waits = 0 }
        switch answer {
        case .confirmed:
            if target == 0 || r.at == 0 { zeroAt = now }
            r.isUntouched = false
            r.unsure = nil
            r.isDisputed = false
            r.arrived(at: target)
            r.levels.append(target)
            if level != nil { level = target }
            watch.note(target)
            if target == 4, let began = r.climbBegan {
                if now - began <= Self.climb { r.codes.insert(.lock) } else if r.stop == nil { r.stop = .tooSlow }
            }
        case .failed:
            r.isUntouched = false
            if r.stop == nil && !r.isCodeDone {
                r.stop = .failed(target)
            } else {
                if level != target { miss(&r) }
                r.stop = r.stop ?? .failed(target)
            }
            // The bike's own word counts more than the answer.
            if level == target { r.arrived(at: target) } else { r.unsure = target }
        case .noAnswer:
            // It can still arrive, and nobody knows where the bike is then.
            r.stop = .noAnswer(target)
            r.isUntouched = false
            r.unanswered = target
            r.isSilent = true
        case .notSent:
            // Nothing was written, so the same level can be asked for again. Not if somebody was quicker on the display.
            if level == target {
                r.arrived(at: target)
                r.unsure = nil
                r.stop = r.stop ?? .changed
            } else if r.stop != nil {
                miss(&r)
            } else {
                r.waits += 1
                if r.waits < Self.tries, let last = r.last { r.steps = [last] + r.steps } else { r.stop = .busy }
            }
        }
        run = r
    }

    /// Call it many times a second. At most one order at a time.
    mutating func tick(_ now: Double) -> Order? {
        guard var r = run else { return nil }
        if r.stop == nil && !r.isCodeDone, let why = blocks(now).first(where: { $0 != .levelOpen }) { r.stop = .block(why) }
        if !bike.isReady {
            r.stop = .block(.notConnected)
            return end(r)
        }
        guard r.open == nil else {
            run = r
            return nil
        }
        if let since = r.doubtSince {
            guard now - since >= Self.doubt, let level else {
                run = r
                return nil
            }
            change(&r, to: level)
        }
        // The way down begins where the bike says that it is, and never where the app remembers it.
        if let level, level != r.at {
            if r.stop == nil { r.stop = .changed }
            r.arrived(at: level)
        }
        if r.isSilent || bike.isAssistActive { return end(r) }

        var next: Int?
        if r.stop == nil {
            next = step(&r, now)
            if next == nil && r.stop == nil && r.steps.isEmpty { return end(r) }
        }
        if r.stop != nil {
            if r.at == 0 {
                // A refused +1 can have been taken all the same. Then the bike says so in a moment.
                guard r.unsure == nil || now - r.overAt >= Self.doubt else {
                    run = r
                    return nil
                }
                return end(r)
            }
            next = r.at - 1
        }
        guard let next, now >= r.sentAt + Self.pace, now >= r.overAt + Self.gap else {
            run = r
            return nil
        }
        if r.stop == nil {
            if r.steps.first == .climb(1) { r.climbBegan = now }
            r.last = r.steps.removeFirst()
        }
        r.open = next
        r.sentAt = now
        run = r
        return .send(next)
    }

    /// The level that comes now. Nil while it waits, or when nothing is left.
    private func step(_ r: inout Run, _ now: Double) -> Int? {
        switch r.steps.first {
        case nil: return nil
        case let .level(n): return n
        case .clear:
            guard zeroAt.map({ now - $0 >= Self.clearOfZero }) ?? true else { return nil }
        case .stay:
            guard now - max(r.overAt, r.started) >= Self.stay else { return nil }
        case let .climb(n):
            // As slow as the last answer was, the rest would take too long. Better to turn back before +4 than after it.
            if n > 1, let began = r.climbBegan {
                let wait = r.overAt - r.sentAt, left = Double(4 - n)
                let end = max(now, r.sentAt + Self.pace, r.overAt + Self.gap) + left * max(Self.pace, wait + Self.gap) + wait
                if end > began + Self.climb { r.stop = .tooSlow }
            }
            return r.stop == nil ? n : nil
        }
        r.steps.removeFirst()
        return step(&r, now)
    }

    private mutating func end(_ r: Run) -> Order {
        var mayBeCapped = r.mayBeCapped
        // What had no answer can have arrived.
        let lost = r.unanswered ?? r.open ?? r.unsure
        if let lost {
            var last = r.watch
            last.note(lost)
            if last.mayBeCap { mayBeCapped = true }
        }
        run = nil
        return .over(Report(goal: r.goal, stop: r.stop, levels: r.levels, codes: r.codes, mayBeCapped: mayBeCapped,
                            isAtZero: r.at == 0 && lost == nil && !r.isDisputed, lastLevel: lastLevel,
                            isUntouched: r.isUntouched && lost == nil))
    }

    // MARK: - For the page

    struct Progress: Equatable {
        var goal: Goal
        var words: String
        /// False when it only goes down.
        var canCancel: Bool
    }

    func progress(_ now: Double) -> Progress? {
        guard let r = run else { return nil }
        let words: String
        if r.stop != nil {
            words = "Stopped. Going down to 0"
        } else if r.isCodeDone {
            words = "Code sent. Going down to 0"
        } else if let open = r.open {
            words = "Sending \(name(open))"
        } else {
            switch r.steps.first {
            case .clear: words = "Waiting at +2: from level 0, +4 within 4 s would lock the bike"
            case .stay: words = "Standing at 0 for a second"
            case let .level(n), let .climb(n): words = "Sending \(name(n))"
            case nil: words = "Code sent"
            }
        }
        return Progress(goal: r.goal, words: words, canCancel: r.stop == nil && !r.isCodeDone)
    }
}

private func name(_ level: Int) -> String { level == 0 ? "0" : "+\(level)" }

// MARK: - In words

extension LockCode {
    /// Why a code cannot start, or why it stopped.
    enum Block: Equatable {
        case notConnected, displayUnread, display(String), versionUnread, version, level, assist, wheelieOpen, levelOpen
        case speedUnknown, moving, settling, batteryUnknown, power, rise, charging

        static let examples: [Block] = [.notConnected, .displayUnread, .display("250426"), .versionUnread, .version, .level, .assist,
                                        .wheelieOpen, .levelOpen, .speedUnknown, .moving, .settling, .batteryUnknown, .power, .rise,
                                        .charging]

        var words: String {
            switch self {
            case .notConnected: return "Not connected to the bike."
            case .displayUnread: return "The display's build is not read yet."
            case let .display(build): return "The display has build \(build), not 221122."
            case .versionUnread: return "The controller version is not read yet."
            case .version: return "The controller version is not 341, 345, 346 or 350."
            case .level: return "No level read yet."
            case .assist: return "The wheelie assist is active."
            case .wheelieOpen: return "The wheelie screen is open."
            case .levelOpen: return "The bike has not confirmed the last level yet."
            case .speedUnknown: return "No speed in the last 3 s, from GPS or the display."
            case .moving: return "The bike moves, or did less than 3 s ago."
            case .settling: return "The bike has to stand still for 3 s."
            case .batteryUnknown: return "No battery amps in the last 3 s."
            case .power: return "The battery gives too much power for a standing bike. It has to be 1\u{00A0}A or less. "
                + "Switch the lights off if they are on."
            case .rise: return "The battery began to give more power than at the start."
            case .charging: return "The battery is charging."
            }
        }
    }

    enum Stop: Equatable {
        case block(Block), cancelled, left, changed, busy, tooSlow, failed(Int), noAnswer(Int)

        var words: String {
            switch self {
            case .block(.notConnected): return "The connection ended."
            case let .block(why): return why.words
            case .cancelled: return "You cancelled."
            case .left: return "The app was not in front any more."
            case .changed: return "The bike reported another level than the one sent."
            case .busy: return "The connection had no room for the next level."
            case .tooSlow: return "The bike answered too slowly for the lock code."
            case let .failed(level): return "The bike has not confirmed \(name(level))."
            case let .noAnswer(level): return "No answer for \(name(level)), so nothing more was sent."
            }
        }
    }

    /// How it ended. It says what was sent, and never that the bike is locked or not: the bike does not tell.
    struct Report: Equatable {
        let goal: Goal
        /// Nil when all of it was sent.
        let stop: Stop?
        /// Every level that the bike confirmed.
        private(set) var levels: [Int]
        let codes: Set<LevelCode>
        /// Down from +2 by way of +1 is the code of the cap, if the bike came to +2 from +1. That cannot be avoided without
        /// going up after a stop.
        let mayBeCapped: Bool
        let isAtZero: Bool
        /// What the bike reported last, also when the connection ended after that.
        let lastLevel: Int?
        /// Nothing can have reached the bike.
        let isUntouched: Bool
        /// The answer that was missing came after the end.
        private(set) var isAnsweredLate = false
        /// There was another connection after the end, or there is none now. A missing answer does not matter any more.
        private(set) var isLinkOver = false

        init(goal: Goal, stop: Stop?, levels: [Int], codes: Set<LevelCode>, mayBeCapped: Bool, isAtZero: Bool, lastLevel: Int?,
             isUntouched: Bool) {
            (self.goal, self.stop, self.levels, self.codes) = (goal, stop, levels, codes)
            (self.mayBeCapped, self.isAtZero, self.lastLevel, self.isUntouched) = (mayBeCapped, isAtZero, lastLevel, isUntouched)
        }

        mutating func linkIsOver() { isLinkOver = true }

        /// `ok`: the bike took the level after all. If not, still nobody knows.
        mutating func heardLate(_ ok: Bool) {
            guard ok, case let .noAnswer(level) = stop, !isAnsweredLate else { return }
            isAnsweredLate = true
            levels.append(level)
        }

        private static let check = "Check at level 0, on level ground: open the throttle slowly."

        var title: String {
            guard stop == nil else { return "Stopped." }
            switch goal {
            case .unlock: return "Unlock code sent."
            case .unlockCapped: return "Unlock and cap codes sent."
            case .lock: return "Lock code sent."
            }
        }

        /// For the line above the level control, when the page is not there any more.
        var short: String {
            let first = "\(title) \(lines[0])"
            if stop == nil { return first }
            if case let .noAnswer(level) = stop, !isAnsweredLate {
                return "\(title) No answer for \(name(level)). The bike may or may not be locked. "
                    + "If the level control stays off, tap Disconnect, then Reconnect."
            }
            return first + (isUntouched ? " \(lines[1])" : " The bike may or may not be locked. The page \"Lock and speed cap\" says more.")
        }

        /// The bike's own word on where it is, when that is not what everybody expects or was in doubt.
        func now(level: Int?) -> String? {
            guard let level, level != 0 || !(isAtZero || isUntouched) else { return nil }
            // The report has just said that, unless there was another connection.
            if level == lastLevel && level != 0 && !isLinkOver && stop != .block(.notConnected) { return nil }
            return "The bike says that it is at \(name(level)) now."
        }

        /// It went from 0 to +4, or may have, so the bike can be locked now.
        var mayBeLocked: Bool { goal == .lock && (levels.contains(4) || stop == .noAnswer(4) || stop == .failed(4)) }

        /// For a run that sent nothing: the level stays what it was.
        private var stays: String { lastLevel.map { $0 == 0 ? "" : " The bike is at \(name($0))." } ?? "" }

        var lines: [String] {
            var lines: [String] = []
            if let stop {
                if isAnsweredLate, case let .noAnswer(level) = stop {
                    lines.append("The answer for \(name(level)) came too late, so nothing more was sent.")
                } else {
                    lines.append(stop.words)
                }
                if isUntouched { return lines + ["No level was sent, so the app has changed nothing." + stays] }
                if !levels.isEmpty { lines.append("Levels sent: \(levels.map(name).joined(separator: ", ")).") }
                if codes.contains(.lock) {
                    lines.append("The whole lock code was entered.")
                } else if codes.contains(.unlock) {
                    lines.append("The whole unlock code was entered." + (goal == .unlockCapped && !mayBeCapped ? " The cap code was not." : ""))
                }
                if stop == .tooSlow && !levels.contains(4) {
                    lines.append("+4 was not sent, so this did not lock the bike.")
                } else {
                    lines.append("The bike may or may not be locked. " + Self.check)
                }
            } else {
                lines.append("The bike does not say if it is locked. " + Self.check + (goal == .lock ? " A locked bike gives nothing." : ""))
                if goal == .unlockCapped { lines.append("The bike does not report the cap. Check your speed on GPS.") }
            }
            if mayBeCapped { lines.append("The way down can also have set the 20 mph cap. The unlock code lifts it.") }
            if case .noAnswer = stop, !isAnsweredLate, !isLinkOver {
                lines.append("The level control stays off until the bike answers. To get it back sooner, tap Disconnect, then Reconnect.")
            }
            if !isAtZero {
                let last = lastLevel.map { $0 == 0 ? "" : ": the last it reported is \(name($0))" } ?? ""
                lines.append("The bike may not be at level 0\(last). Look at its display and go down to 0 first.")
            }
            return lines
        }
    }
}

extension LockCode.Goal {
    var name: String {
        switch self {
        case .unlock: return "Unlock, no cap"
        case .unlockCapped: return "Unlock, 20 mph cap"
        case .lock: return "Lock"
        }
    }

    /// What it sends, in short.
    var path: String {
        switch self {
        case .unlock: return "+3, +2, +3, +4, then down to 0"
        case .unlockCapped: return "The same, then +1, +2, +1, 0"
        case .lock: return "From 0 up to +4, then down to 0"
        }
    }
}
