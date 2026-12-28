import Foundation

/// Sets the amp limit of firmware r350. The controller has no command for it: it watches the drive-mode byte, and a knock on that byte
/// sets a step: 1, X, 1, X + 4, 1 (`AmpLimit.code`). It has to see each code for 0.25 to 1.2 s, and it sees a write up to 0.1 s after
/// the display took it. This file decides which code is written, when, and what may be said about it. It writes nothing itself.
///
/// Two codes of 2 to 11 in a row arm the wheelie assist. So a code other than 1 is given out only after the bike has confirmed a 1 and
/// nothing is open, and 2 is never given out.
struct LimitKnock {
    /// What became of one write.
    enum Answer: CaseIterable { case confirmed, failed, noAnswer, notSent }

    /// `ask`: read the version once, because no word of it came by itself.
    enum Order: Equatable { case send(Int), ask }

    /// What the app knows about the bike apart from its version.
    struct Bike: Equatable {
        /// Lost: the app has stopped sending while it was armed. The controller may hold it until STOP.
        enum Assist { case off, on, lost }
        var isReady = false
        var assist = Assist.off
        var isLockRunning = false
        /// The app is not in front, or the wheelie screen is open. Then nobody sees the slider, and ARM may come next.
        var isAway = false
    }

    /// The first number is the step in force, as the bike said it.
    enum Status: Equatable {
        case unread, unsupported, assist, assistLost, lock(Int)
        case on(Int), sending(Int, to: Int), waiting(Int, for: Int), throttle(Int, for: Int), unconfirmed(Int)
    }

    // Seconds.
    /// Each code, from its answer to the next write.
    static let hold = 0.45
    static let longestAnswer = 0.6
    /// From the write of a code until the next one is confirmed. With the 0.1 s until the controller sees that, it is 1.1 s.
    static let longestCode = 1.0
    /// At 1 after a try that was given up. In more than 1.2 s the controller forgets what it has seen.
    static let rest = 1.5
    static let tries = 3
    /// The controller says its version every 3 s, and the display passes on a change a little later.
    static let patience = 8.0
    static let asksAfter = 5.5

    private enum Job: Equatable {
        case none, sending(Int), failed(Int)
        /// All five codes are confirmed.
        case awaiting(Int, since: Double)
    }

    /// One try at the five codes.
    private struct Attempt {
        let codes: [Int]
        /// The code that is open or comes next.
        var next = 0
        var dueAt: Double
        /// When the code before it was given out.
        var lastSentAt = Double.infinity
    }

    private struct Open {
        let code: Int
        let at: Double
        /// It belongs to `attempt`. False once that was given up.
        var counts: Bool
    }

    private var bike = Bike()
    private var version: Int?
    private var job = Job.none
    private var attempt: Attempt?
    private var open: Open?
    private var failures = 0
    /// Before that nothing is tried again.
    private var pauseUntil = -Double.infinity

    /// The byte may stand on another code than 1. Then the next thing it gets from here is a 1.
    private var isByteOff = false
    private var misses = 0
    /// The controller may remember a part of a knock.
    private var isPartial = false
    /// Since when the byte is at 1, if that is known.
    private var oneSince: Double?
    /// The controller may have been told another step than the one in force: a higher one waits there for the throttle.
    private var mayWait = false
    /// Arming the assist sets Full. What the bike said before that counts no more.
    private var isDoubtful = false
    private var askAt: Double?

    private var reported: Int? { AmpLimit.step(version: version) }

    // MARK: - What is heard

    mutating func link(_ new: Bike, now: Double) {
        guard new != bike else { return }
        let old = bike
        bike = new
        if new.assist != .off {
            if reported != AmpLimit.full { isDoubtful = true }
            // The byte is the assist's now, and STOP leaves it at 0.
            isByteOff = false
            stop(.none)
        } else if old.assist != .off && isDoubtful {
            askAt = now + Self.asksAfter
        }
        if !new.isReady {
            stop(.none)
        } else if new.isLockRunning || new.isAway, case let .sending(step) = job {
            stop(.failed(step))
        }
        if new.isReady && !old.isReady { misses = 0 }
    }

    /// Every version the bike reports. Nil when the connection is over.
    mutating func heard(version new: Int?, now: Double) {
        let old = reported
        version = new
        guard let step = reported else { return stop(.none) }
        if bike.assist == .off || step == AmpLimit.full { isDoubtful = false }
        switch job {
        case let .awaiting(goal, _):
            if step == goal {
                job = .none
                mayWait = false
            } else if let old, goal > old, step > goal {
                // It waited for the throttle, and now there is a higher one: the controller has started anew.
                job = .none
            }
        case let .failed(goal):
            if step == goal { mayWait = false }
            if step == goal || step != old { job = .none }
        case .none, .sending: break
        }
    }

    // MARK: - What the person does

    private var isFree: Bool { bike.isReady && bike.assist == .off && !bike.isLockRunning && reported != nil }

    /// When the finger lifts. False when it is not possible now.
    mutating func choose(_ step: Int, now: Double) -> Bool {
        guard isFree, !bike.isAway, AmpLimit.steps.indices.contains(step) else { return false }
        switch job {
        case .sending(step), .awaiting(step, _): return true
        default: break
        }
        stop(.none)
        // Not when the controller may be about to change to another one.
        if step == reported && !isDoubtful && !mayWait { return true }
        job = .sending(step)
        failures = 0
        pauseUntil = now
        return true
    }

    // MARK: - Sending

    /// At once, wherever it is. What is open stays open until it is answered, and counts for nothing.
    private mutating func stop(_ new: Job) {
        if let attempt, attempt.next > 0 { isPartial = true }
        attempt = nil
        open?.counts = false
        job = new
    }

    private mutating func giveUp(_ step: Int, now: Double) {
        failures += 1
        pauseUntil = now + 0.25
        stop(failures < Self.tries ? .sending(step) : .failed(step))
        isPartial = true
        // Counted anew from the 1 that comes next.
        oneSince = nil
    }

    mutating func written(_ answer: Answer, now: Double) {
        guard let o = open else { return }
        open = nil
        // After the assist has begun, the byte is what the assist has made of it.
        if answer != .notSent && bike.assist == .off {
            if o.code != 1 {
                isByteOff = true
                oneSince = nil
            } else if answer == .confirmed {
                isByteOff = false
                oneSince = oneSince ?? now
                misses = 0
            }
        }
        guard o.counts, case let .sending(step) = job, var a = attempt else {
            if o.code == 1 && answer != .confirmed && answer != .notSent {
                misses += 1
                pauseUntil = max(pauseUntil, now + 0.5)
            }
            return
        }
        switch answer {
        case .notSent: break
        case .failed, .noAnswer: giveUp(step, now: now)
        case .confirmed:
            guard !isLate(a, o, now) else { return giveUp(step, now: now) }
            a.dueAt = now + Self.hold
            if a.next == 0 && isPartial { a.dueAt = max(a.dueAt, (oneSince ?? now) + Self.rest) }
            if a.next == 3 { mayWait = true }
            a.lastSentAt = o.at
            a.next += 1
            attempt = a
        }
    }

    /// The controller may see one of the codes for too long, or the link is too slow to know.
    private func isLate(_ a: Attempt, _ o: Open?, _ now: Double) -> Bool {
        // The first 1 can stand for as long as it likes.
        if a.next >= 2 && a.next < a.codes.count && now - a.lastSentAt > Self.longestCode { return true }
        return now - (o?.at ?? a.dueAt) > Self.longestAnswer
    }

    /// Call it many times a second while `isBusy`, and now and then otherwise. At most one order at a time.
    mutating func tick(_ now: Double) -> Order? {
        if let o = open {
            if o.counts, case let .sending(step) = job, let a = attempt, isLate(a, o, now) { giveUp(step, now: now) }
            return nil
        }
        guard isFree else { return nil }
        if case let .sending(step) = job {
            if attempt == nil {
                guard now >= pauseUntil else { return nil }
                let x = AmpLimit.code(step)
                attempt = Attempt(codes: [1, x, 1, x + 4, 1], dueAt: now)
            }
            guard let a = attempt, now >= a.dueAt else { return nil }
            guard a.next < a.codes.count else {
                stop(.none)
                (isPartial, failures, askAt) = (false, 0, nil)
                if step != reported || isDoubtful { job = .awaiting(step, since: now) }
                return nil
            }
            if isLate(a, nil, now) {
                giveUp(step, now: now)
                return nil
            }
            // From here on the controller has a part of it, whatever the answer will be.
            if a.next > 0 { isPartial = true }
            if a.next == 3 { mayWait = true }
            open = Open(code: a.codes[a.next], at: now, counts: true)
            return .send(a.codes[a.next])
        }
        if isByteOff && misses < Self.tries && now >= pauseUntil {
            open = Open(code: 1, at: now, counts: false)
            return .send(1)
        }
        if case let .awaiting(step, since) = job, step <= (reported ?? 0) {
            if now - since >= Self.patience {
                job = .failed(step)
            } else if now - since >= Self.asksAfter && askAt == nil && !bike.isAway {
                askAt = .infinity
                return .ask
            }
        }
        if isDoubtful, !bike.isAway, let at = askAt, now >= at {
            askAt = nil
            return .ask
        }
        return nil
    }

    /// The time matters now.
    var isBusy: Bool {
        if open != nil { return true }
        guard isFree else { return false }
        if case .sending = job { return true }
        return isByteOff && misses < Self.tries
    }

    // MARK: - For the page

    var status: Status {
        guard bike.isReady, version != nil else { return .unread }
        guard let reported else { return .unsupported }
        // In doubt it is Full: the app must not show a limit that may be gone.
        let step = isDoubtful ? AmpLimit.full : reported
        switch bike.assist {
        case .on: return .assist
        case .lost: return .assistLost
        case .off: break
        }
        if bike.isLockRunning { return .lock(step) }
        switch job {
        case let .sending(goal): return .sending(step, to: goal)
        case let .awaiting(goal, _): return goal > step ? .throttle(step, for: goal) : .waiting(step, for: goal)
        case .failed: return .unconfirmed(step)
        case .none: return isDoubtful ? .unconfirmed(step) : .on(step)
        }
    }
}
