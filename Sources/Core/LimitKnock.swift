import Foundation

/// Sets the amp limit of firmware r350. The controller has no command for it: it watches the drive-mode byte, and a knock on that byte
/// sets a step: 1, X, 1, X + 4, 1 (`AmpLimit.code`). It has to see each code for 0.25 to 1.2 s, and it sees a write up to 0.1 s after
/// the display took it. This file decides which code is written, when, and what may be said about it. It writes nothing itself.
///
/// Two codes of 2 to 11 in a row arm the wheelie assist. Then it locks, +4 gives no drive, and only a 0 with the throttle closed ends
/// that. So no code is given out before the bike has confirmed the one before it, and 2 is never given out. After a knock that was cut
/// off, or that the bike never reported, a 0 comes first: as soon as it is possible, and again before the next knock. The same when the
/// bike goes from a limit to Full, because a locked assist looks just like that. And the first knock of all begins with a 0.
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
        /// The app is not in front, or the riding page is not there. Then nobody sees the slider, and ARM may come next.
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
    static let tries = 3
    /// The controller says its version every 3 s, and the display passes on a change a little later.
    static let patience = 8.0
    static let asksAfter = 5.5
    /// And then again, as long as there is something to hear.
    static let asksEvery = 6.0
    /// A higher step that has waited this long for the throttle can be sent once more.
    static let repeatsAfter = 10.0
    /// The riding page stays while codes are sent, but no longer than 10 s. It looks once a second.
    static let longestStay = 9.0

    private enum Job: Equatable {
        case none, sending(Int), failed(Int)
        /// All five codes are confirmed.
        case awaiting(Int, since: Double)
    }

    /// One try at the five codes, with a 0 before them if there was a try before.
    private struct Attempt {
        let codes: [Int]
        /// Where X stands.
        var x: Int { codes.count - 4 }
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
    private var chosenAt = -Double.infinity
    /// Before that nothing is tried again.
    private var pauseUntil = -Double.infinity

    /// A knock was cut off and the byte has had no 0 since.
    private var needsZero = false
    private var misses = 0
    /// The next knock begins with a 0, also if there was one in between: the throttle may have been open then.
    private var startsWithZero = true
    /// The controller may have been told another step than the one in force: a higher one waits there for the throttle.
    private var mayWait = false
    /// Arming the assist sets Full. What the bike said before that counts no more, and it can still arrive after STOP. The same when
    /// the link was lost with a knock under way.
    private var isDoubtful = false
    /// From then on a report ends the doubt. Not while the assist runs or the link is gone.
    private var doubtEnds = Double.infinity
    private var askAt = Double.infinity
    /// The step that was reported last, also on an earlier connection.
    private var known: Int?

    private var reported: Int? { AmpLimit.step(version: version) }
    /// In doubt it is Full: the app must not show a limit that may be gone.
    private var inForce: Int { isDoubtful ? AmpLimit.full : reported ?? AmpLimit.full }

    // MARK: - What is heard

    mutating func link(_ new: Bike, now: Double) {
        guard new != bike else { return }
        let old = bike
        bike = new
        if new.assist != .off {
            if reported != AmpLimit.full || job != .none || mayWait { isDoubtful = true }
            doubtEnds = .infinity
            stop(.none)
            // The byte is the assist's now, and STOP leaves it at 0.
            needsZero = false
        } else if old.assist != .off || new.isReady && !old.isReady {
            waitForTruth(now)
        }
        if !new.isReady {
            linkEnds(now)
        } else if new.isLockRunning || new.isAway, case let .sending(step) = job {
            stop(.failed(step))
        }
        if new.isReady && !old.isReady { misses = 0 }
    }

    /// Every version the bike reports. Nil when the connection is over.
    mutating func heard(version new: Int?, now: Double) {
        let old = known
        version = new
        guard let step = reported else { return linkEnds(now) }
        known = step
        guard bike.assist == .off else {
            if step != AmpLimit.full { isDoubtful = true }
            return
        }
        // The controller has started anew, or did what it was asked for, or took a knock for the assist's codes and is locked.
        if step == AmpLimit.full, let old, old != step { clear() }
        if now >= doubtEnds { isDoubtful = false }
        guard !isDoubtful else { return }
        switch job {
        case let .awaiting(goal, _):
            if step == goal {
                job = .none
                mayWait = false
                // It may have been there already when it was asked for.
                if step == AmpLimit.full { clear() }
            } else if let old, goal > old, step > goal {
                // It waited for the throttle, and that is over now.
                job = .none
            }
        case let .failed(goal):
            if step == goal { mayWait = false }
            if step == goal || step != old { job = .none }
        case .none, .sending: break
        }
    }

    private mutating func linkEnds(_ now: Double) {
        // Nobody will say any more what became of that one. And what is read first after this can be from before it.
        switch job {
        case .awaiting:
            clear()
            isDoubtful = true
        case .sending: isDoubtful = true
        case .none, .failed: if mayWait { isDoubtful = true }
        }
        stop(.none)
        waitForTruth(now)
    }

    /// The controller says its version every 3 s and the display is a little behind, so from then on a report is true.
    private mutating func waitForTruth(_ now: Double) {
        guard isDoubtful else { return }
        doubtEnds = bike.isReady && bike.assist == .off ? now + Self.asksAfter : .infinity
        askAt = doubtEnds
    }

    // MARK: - What the person does

    private var isFree: Bool { bike.isReady && bike.assist == .off && !bike.isLockRunning && reported != nil }

    /// When the finger lifts. False when it is not possible now.
    mutating func choose(_ step: Int, now: Double) -> Bool {
        guard isFree, !bike.isAway, AmpLimit.steps.indices.contains(step) else { return false }
        switch job {
        case .sending(step): return true
        case let .awaiting(goal, since):
            if goal == step && (step <= inForce || now - since < Self.repeatsAfter) { return true }
            startsWithZero = true   // nobody knows what became of that one
        default: break
        }
        stop(.none)
        // Not when the controller may be about to change to another one.
        if step == reported && !isDoubtful && !mayWait { return true }
        job = .sending(step)
        failures = 0
        (chosenAt, pauseUntil) = (now, now)
        return true
    }

    // MARK: - Sending

    /// At once, wherever it is. What is open stays open until it is answered, and counts for nothing.
    private mutating func stop(_ new: Job) {
        if let attempt, attempt.next >= attempt.x { clear() }
        attempt = nil
        open?.counts = false
        job = new
    }

    private mutating func clear() {
        (needsZero, startsWithZero, misses) = (true, true, 0)
    }

    private mutating func giveUp(_ step: Int, now: Double) {
        failures += 1
        pauseUntil = now + 0.25
        stop(failures < Self.tries ? .sending(step) : .failed(step))
        clear()
    }

    mutating func written(_ answer: Answer, now: Double) {
        guard let o = open else { return }
        open = nil
        if o.code == 0 && answer == .confirmed { (needsZero, misses) = (false, 0) }
        guard o.counts, case let .sending(step) = job, var a = attempt else {
            // It goes on asking a link that has no turn for it, and gives up on one that says no.
            if o.code == 0 && answer != .confirmed {
                if answer != .notSent { misses += 1 }
                pauseUntil = max(pauseUntil, now + 0.25)
            }
            return
        }
        switch answer {
        case .notSent: break
        case .failed, .noAnswer: giveUp(step, now: now)
        case .confirmed:
            guard !isLate(a, o, now) else { return giveUp(step, now: now) }
            a.dueAt = now + Self.hold
            a.lastSentAt = o.at
            a.next += 1
            attempt = a
        }
    }

    /// The controller may see one of the codes for too long, or the link is too slow to know.
    private func isLate(_ a: Attempt, _ o: Open?, _ now: Double) -> Bool {
        // What is before X can stand for as long as it likes.
        if a.next > a.x && a.next < a.codes.count && now - a.lastSentAt > Self.longestCode { return true }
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
                attempt = Attempt(codes: (startsWithZero ? [0] : []) + [1, x, 1, x + 4, 1], dueAt: now)
            }
            guard let a = attempt, now >= a.dueAt else { return nil }
            guard a.next < a.codes.count else {
                (attempt, job) = (nil, .none)
                (startsWithZero, failures) = (needsZero, 0)
                if step != reported || isDoubtful {
                    job = .awaiting(step, since: now)
                    askAt = min(isDoubtful ? askAt : .infinity, now + Self.asksAfter)
                } else if step == AmpLimit.full {
                    // No report can say whether it was taken for the assist's codes.
                    clear()
                }
                return nil
            }
            if isLate(a, nil, now) {
                giveUp(step, now: now)
                return nil
            }
            // The controller may know the step from here on, whatever the answer will be.
            if a.next == a.x + 2 { mayWait = true }
            open = Open(code: a.codes[a.next], at: now, counts: true)
            return .send(a.codes[a.next])
        }
        if needsZero && misses < Self.tries && now >= pauseUntil {
            open = Open(code: 0, at: now, counts: false)
            return .send(0)
        }
        var isWaiting = isDoubtful
        if case let .awaiting(step, since) = job {
            isWaiting = true
            // A higher one waits as long as the throttle is open.
            if step <= inForce && now - since >= Self.patience {
                job = .failed(step)
                clear()
                return nil
            }
        }
        guard isWaiting, !bike.isAway, now >= askAt else { return nil }
        askAt = now + Self.asksEvery
        return .ask
    }

    /// The time matters now.
    var isBusy: Bool {
        if open != nil { return true }
        guard isFree else { return false }
        if case .sending = job { return true }
        return needsZero && misses < Self.tries
    }

    // MARK: - For the page

    func isSending(_ now: Double) -> Bool {
        guard case .sending = job else { return false }
        return now - chosenAt < Self.longestStay
    }

    var status: Status {
        guard bike.isReady, version != nil else { return .unread }
        guard reported != nil else { return .unsupported }
        let step = inForce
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
