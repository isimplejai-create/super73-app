import XCTest

/// What the controller makes of the levels it gets: the last four that differ, and how long 0 to +4 took. Written apart
/// from the app's own `CodeWatch`, so that one mistake cannot hide in both.
private struct Controller {
    enum Code: Equatable { case unlock, cap, lock }
    private(set) var seen: [Int] = []
    private(set) var made: [Code] = []
    private var leftZero: Double?

    /// `t` is when the level counts. For a lock that must not happen the climb is taken as short as it can have been.
    mutating func take(_ level: Int, earliest: Double, latest: Double, mustLock: Bool = false) {
        guard seen.last != level else { return }
        if seen.last == 0 { leftZero = mustLock ? earliest : latest }
        seen.append(level)
        let last = Array(seen.suffix(4))
        if last == [3, 2, 3, 4] { made.append(.unlock) }
        if last == [1, 2, 1, 0] { made.append(.cap) }
        if level == 4, let left = leftZero, (mustLock ? latest : earliest) - left <= 4 { made.append(.lock) }
    }
}

/// A bike that answers, and a clock. Readings come as they do on the road: a speed each second, amps every 1.2 s.
private final class Rig {
    var code = LockCode()
    var now = 100.0
    var ack: (_ n: Int, _ level: Int) -> Double = { _, _ in 0.06 }
    /// How long the link waits for its turn before it really writes.
    var queue: (_ n: Int) -> Double = { _ in 0 }
    private(set) var wrote: [(level: Int, t: Double)] = []
    var answer: (_ n: Int, _ level: Int) -> LockCode.Answer = { _, _ in .confirmed }
    var mph: Double? = 0
    var mA: Int? = 0
    var bike = LockCode.Bike(isReady: true, build: "221122", version: .accepted)
    private(set) var sent: [(level: Int, t: Double)] = []
    private(set) var confirmed: [(level: Int, t: Double)] = []
    private(set) var report: LockCode.Report?
    /// Where the bike is, whatever the app thinks.
    var real = 0
    private var open: (level: Int, due: Double, n: Int, wrote: Double)?
    private var lastSpeed = -10.0, lastAmps = -10.0
    var onStep: (Rig) -> Void = { _ in }

    init(at levels: Int?..., standing: Double = 6) {
        code.link(bike, now: now)
        for level in levels {
            code.reported(level, now: now)
            real = level ?? 0
            wait(0.6)
        }
        wait(standing)
    }

    func step(_ dt: Double = 0.05) {
        now += dt
        if let mph, now - lastSpeed >= 1 { code.speed(mph: mph, from: .gps, at: now); lastSpeed = now }
        if let mA, now - lastAmps >= 1.2 { code.battery(mA: mA, at: now); lastAmps = now }
        code.link(bike, now: now)
        if let o = open, now >= o.due - 1e-9 {
            open = nil
            guard bike.isReady else { return }
            let how = answer(o.n, o.level)
            if how == .confirmed {
                code.reported(o.level, now: now)
                real = o.level
                confirmed.append((o.level, now))
            }
            code.written(how, now: now, took: now - o.wrote)
        }
        onStep(self)
        switch code.tick(now) {
        case let .send(level):
            XCTAssertNil(open, "one write at a time")
            XCTAssertNil(report, "nothing after the end")
            sent.append((level, now))
            let begins = now + queue(sent.count)
            wrote.append((level, begins))
            open = (level, begins + ack(sent.count, level), sent.count, begins)
        case let .over(r):
            XCTAssertNil(report)
            report = r
        case nil: break
        }
    }

    func wait(_ seconds: Double) { for _ in 0..<Int((seconds / 0.05).rounded()) { step() } }

    @discardableResult
    func run(_ goal: LockCode.Goal, file: StaticString = #filePath, line: UInt = #line) -> LockCode.Report? {
        XCTAssertTrue(code.start(goal, now: now), "\(code.blocks(now))", file: file, line: line)
        for _ in 0..<1200 where report == nil { step() }
        XCTAssertNotNil(report, "it ends", file: file, line: line)
        XCTAssertFalse(code.isRunning, file: file, line: line)
        // And stays ended.
        let count = sent.count
        wait(8)
        XCTAssertEqual(sent.count, count, file: file, line: line)
        return report
    }

    var levels: [Int] { sent.map(\.level) }

    func controller(after start: [Int], mustLock: Bool = false) -> Controller {
        var c = Controller()
        start.forEach { c.take($0, earliest: -100, latest: -100) }
        for (i, s) in sent.enumerated() where i < confirmed.count {
            c.take(s.level, earliest: s.t, latest: confirmed[i].t, mustLock: mustLock)
        }
        return c
    }
}

final class LockCodeTests: XCTestCase {
    private let acks = [0.06, 0.15, 0.4]

    // MARK: The levels, from every start

    func testUnlock() {
        let ways: [Int: [Int]] = [0: [1, 2], 1: [2], 2: [], 3: [2], 4: [3, 2]]
        for (from, way) in ways {
            let rig = Rig(at: from)
            let r = rig.run(.unlock)
            XCTAssertEqual(rig.levels, way + [3, 2, 3, 4, 3, 2, 1, 0], "from \(from)")
            XCTAssertNil(r?.stop)
            XCTAssertEqual(rig.controller(after: [from]).made, [.unlock], "from \(from)")
        }
    }

    func testUnlockWithTheCap() {
        let ways: [Int: [Int]] = [0: [1, 2], 1: [2], 2: [], 3: [2], 4: [3, 2]]
        for (from, way) in ways {
            let rig = Rig(at: from)
            let r = rig.run(.unlockCapped)
            XCTAssertEqual(rig.levels, way + [3, 2, 3, 4, 3, 2, 1, 0, 1, 2, 1, 0], "from \(from)")
            XCTAssertNil(r?.stop)
            XCTAssertEqual(rig.controller(after: [from]).made, [.unlock, .cap], "from \(from)")
        }
    }

    func testLock() {
        for from in 0...4 {
            for ack in acks {
                let rig = Rig(at: from)
                rig.ack = { _, _ in ack }
                let r = rig.run(.lock)
                XCTAssertEqual(rig.levels, Array((0..<from).reversed()) + [1, 2, 3, 4, 3, 2, 1, 0], "from \(from)")
                XCTAssertNil(r?.stop)
                XCTAssertEqual(rig.controller(after: [from], mustLock: true).made, [.lock], "from \(from), \(ack)")
            }
        }
    }

    /// The level before the first one is not known, or the person came to it by hand. Then the way down can be the cap
    /// code, and the app says so. It is never the unlock code or the lock.
    func testWhatWasBeforeNeverUnlocksOrLocksByAccident() {
        for goal in LockCode.Goal.allCases {
            for before in 0...4 {
                for from in [before - 1, before + 1] where (0...4).contains(from) {
                    let rig = Rig(at: from, before, from)
                    let r = rig.run(goal)
                    let made = rig.controller(after: [from, before, from]).made
                    switch goal {
                    case .unlock: XCTAssertEqual(made, [.unlock])
                    case .unlockCapped: XCTAssertEqual(made, [.unlock, .cap])
                    case .lock:
                        XCTAssertEqual(made.filter { $0 != .cap }, [.lock])
                        // A little too careful is right: what was before "from" is not known to the app.
                        if made.contains(.cap) { XCTAssertEqual(r?.mayBeCapped, true, "\(before) \(from)") }
                        if from >= 3 { XCTAssertEqual(r?.mayBeCapped, false) }
                    }
                }
            }
        }
    }

    // MARK: Time

    func testNeverFasterThanAPersonAndNeverBeforeTheAnswer() {
        for goal in LockCode.Goal.allCases {
            for from in 0...4 {
                for ack in acks {
                    let rig = Rig(at: from)
                    rig.ack = { _, _ in ack }
                    rig.run(goal)
                    for (a, b) in zip(rig.sent, rig.sent.dropFirst()) {
                        XCTAssertGreaterThanOrEqual(b.t - a.t, 0.5 - 1e-6, "\(goal) from \(from)")
                        XCTAssertGreaterThanOrEqual(b.t - a.t, ack + 0.2 - 1e-6, "\(goal) from \(from)")
                        XCTAssertEqual(abs(b.level - a.level), 1)
                    }
                }
            }
        }
    }

    func testTheClimbToLockTakesLessThan3Point5Seconds() {
        for ack in acks {
            for from in 0...4 {
                let rig = Rig(at: from)
                rig.ack = { _, _ in ack }
                rig.run(.lock)
                let up = rig.levels.lastIndex(of: 4)!
                XCTAssertLessThanOrEqual(rig.confirmed[up].t - rig.sent[up - 3].t, 3.5, "\(ack) from \(from)")
                // It stands at 0 for a second first.
                let since = up == 3 ? 0 : rig.confirmed[up - 4].t
                XCTAssertGreaterThanOrEqual(rig.sent[up - 3].t - since, 1 - 1e-6)
            }
        }
    }

    func testFromZeroTheUnlockCodeWaitsAt2() {
        for ack in acks {
            for goal in [LockCode.Goal.unlock, .unlockCapped] {
                let rig = Rig(at: 0)
                rig.ack = { _, _ in ack }
                rig.run(goal)
                let left = rig.confirmed[0].t, four = rig.sent[5]
                XCTAssertEqual(four.level, 4)
                XCTAssertGreaterThanOrEqual(rig.sent[2].t - left, 5 - 1e-6, "+3 not before 5 s are over")
                XCTAssertFalse(rig.controller(after: [0]).made.contains(.lock))
            }
        }
    }

    /// Down to 0 by hand and up to 1 again, two seconds ago.
    func testAZeroFromJustBeforeCountsToo() {
        let rig = Rig(at: 2, 1, 0, 1, standing: 1.4)
        let left = rig.now - 2
        rig.wait(1.2)
        rig.run(.unlock)
        XCTAssertEqual(rig.levels.prefix(2), [2, 3])
        XCTAssertGreaterThanOrEqual(rig.sent[1].t, left + 5 - 0.1)
    }

    func testAConnectionThatJustBeganMayHaveBeenAtZero() {
        let rig = Rig(at: 2, standing: 2.6)
        let connected = rig.now - 3.2
        rig.run(.unlock)
        XCTAssertGreaterThanOrEqual(rig.sent[0].t, connected + 5 - 0.1)
    }

    func testASlowBikeIsNotLocked() {
        let rig = Rig(at: 0)
        rig.ack = { _, _ in 0.9 }
        let r = rig.run(.lock)
        XCTAssertEqual(r?.stop, .tooSlow)
        XCTAssertFalse(rig.levels.contains(4))
        XCTAssertEqual(rig.levels.last, 0)
        XCTAssertEqual(rig.controller(after: [0]).made, [])
        XCTAssertTrue(r!.lines.contains { $0.contains("did not lock the bike") }, "\(r!.lines)")
    }

    func testAPlus4ThatIsConfirmedTooLateIsNotCalledALock() {
        let rig = Rig(at: 0)
        rig.ack = { _, level in level == 4 ? 2.6 : 0.06 }
        let r = rig.run(.lock)
        XCTAssertEqual(r?.stop, .tooSlow)
        XCTAssertEqual(rig.levels, [1, 2, 3, 4, 3, 2, 1, 0])
        XCTAssertFalse(r!.lines.contains { $0.contains("did not lock") }, "nobody knows")
        XCTAssertTrue(r!.lines.contains { $0.contains("may or may not be locked") })
    }

    // MARK: When it may not start

    private func blocked(_ why: LockCode.Block, at level: Int? = 2, _ change: (Rig) -> Void, file: StaticString = #filePath,
                         line: UInt = #line) {
        let rig = Rig(at: level)
        change(rig)
        rig.code.link(rig.bike, now: rig.now)
        XCTAssertEqual(rig.code.blocks(rig.now), [why], file: file, line: line)
        for goal in LockCode.Goal.allCases { XCTAssertFalse(rig.code.start(goal, now: rig.now), file: file, line: line) }
        rig.step()
        XCTAssertTrue(rig.sent.isEmpty, file: file, line: line)
        XCTAssertNil(rig.report, file: file, line: line)
    }

    func testReady() {
        let rig = Rig(at: 2)
        XCTAssertEqual(rig.code.blocks(rig.now), [])
    }

    func testEveryReasonNotToStart() {
        blocked(.notConnected) { $0.bike.isReady = false }
        blocked(.displayUnread) { $0.bike.build = nil }
        blocked(.display("250426")) { $0.bike.build = "250426" }
        blocked(.versionUnread) { $0.bike.version = .unread }
        blocked(.version) { $0.bike.version = .other }
        blocked(.level, at: nil) { _ in }
        blocked(.assist) { $0.bike.isAssistActive = true }
        blocked(.wheelieOpen) { $0.bike.isWheelieOpen = true }
        blocked(.levelOpen) { $0.bike.isLevelOpen = true }
        blocked(.moving) { $0.mph = 1.0; $0.wait(1.1) }
        blocked(.power) { $0.mA = -1001; $0.wait(1.3) }
        blocked(.charging) { $0.mA = 2100; $0.wait(1.3) }
    }

    func testReadingsOlderThan3SecondsRefuse() {
        blocked(.speedUnknown) { $0.mph = nil; $0.wait(4.05) }
        blocked(.batteryUnknown) { $0.mA = nil; $0.wait(4.25) }
        // Not yet at 1.9 s.
        let rig = Rig(at: 2)
        rig.mph = nil
        rig.mA = nil
        rig.wait(1.75)
        XCTAssertEqual(rig.code.blocks(rig.now), [])
    }

    func testSpeedThatWasNeverKnownRefuses() {
        var code = LockCode()
        code.link(.init(isReady: true, build: "221122", version: .accepted), now: 0)
        code.reported(1, now: 0)
        code.battery(mA: 0, at: 10)
        XCTAssertEqual(code.blocks(10), [.speedUnknown])
        XCTAssertFalse(code.start(.lock, now: 10))
    }

    func testStandingMeansThreeSeconds() {
        let rig = Rig(at: 2)
        rig.mph = 6
        rig.wait(1.1)
        rig.mph = 0.4
        rig.wait(1)
        XCTAssertEqual(rig.code.blocks(rig.now), [.moving])
        rig.wait(3.2)
        XCTAssertEqual(rig.code.blocks(rig.now), [])
        // A first reading after a silence says nothing about the seconds before it.
        rig.mph = nil
        rig.wait(5)
        rig.mph = 0
        rig.wait(1)
        XCTAssertEqual(rig.code.blocks(rig.now), [.settling])
    }

    /// One of the two says that it moves: that is enough.
    func testTheFasterOfTwoSpeedsCounts() {
        let rig = Rig(at: 2)
        rig.code.speed(mph: 3, from: .display, at: rig.now)
        XCTAssertEqual(rig.code.blocks(rig.now), [.moving])
    }

    func testNotANumberIsNotStandingStill() {
        let rig = Rig(at: 2)
        rig.code.speed(mph: .nan, from: .gps, at: rig.now)
        XCTAssertFalse(rig.code.start(.unlock, now: rig.now))
    }

    func testTwoStartsAtOnce() {
        let rig = Rig(at: 2)
        XCTAssertTrue(rig.code.start(.unlock, now: rig.now))
        XCTAssertFalse(rig.code.start(.lock, now: rig.now))
        XCTAssertFalse(rig.code.start(.unlock, now: rig.now))
        for _ in 0..<400 { rig.step() }
        XCTAssertEqual(rig.levels, [3, 2, 3, 4, 3, 2, 1, 0])
    }

    // MARK: Stopping

    /// After a stop there is no step up, it ends at 0, no code that unlocks or locks is made, and a cap that the way down
    /// may have set is told.
    private func checkStop(_ rig: Rig, from: Int, stoppedAt t: Double, _ what: String) {
        guard let r = rig.report else { return XCTFail("no end: \(what)") }
        var at = from
        for s in rig.sent {
            if s.t > t { XCTAssertLessThan(s.level, at, "\(what): only down after a stop") }
            at = s.level
        }
        if !rig.sent.isEmpty { XCTAssertEqual(at, 0, what) }
        let made = rig.controller(after: [from]).made
        if made.contains(.cap) && !(made.contains(.unlock) && r.stop == nil) {
            XCTAssertTrue(r.mayBeCapped, "\(what): \(rig.levels)")
        }
        XCTAssertEqual(r.codes.contains(.unlock), made.contains(.unlock), what)
    }

    func testCancelAtEveryMoment() {
        for goal in LockCode.Goal.allCases {
            for from in 0...4 {
                var after = 0.0
                while true {
                    let rig = Rig(at: from)
                    rig.ack = { _, _ in 0.15 }
                    let due = rig.now + after
                    var stopped: Double?, wasRunning = false
                    rig.onStep = { r in
                        guard stopped == nil, r.now >= due else { return }
                        stopped = r.now
                        wasRunning = r.code.isRunning
                        r.code.stop(.cancelled)
                    }
                    rig.run(goal)
                    guard wasRunning, let t = stopped else { break }
                    checkStop(rig, from: from, stoppedAt: t - 0.01, "\(goal) from \(from), cancelled after \(after)")
                    after += 0.1
                }
                XCTAssertGreaterThan(after, 3)
            }
        }
    }

    func testCancelOfAFinishedCodeChangesNothing() {
        let rig = Rig(at: 2)
        rig.onStep = { if $0.levels.count == 5 { $0.code.stop(.cancelled) } }
        let r = rig.run(.unlock)
        XCTAssertNil(r?.stop)
        XCTAssertEqual(rig.levels, [3, 2, 3, 4, 3, 2, 1, 0])
    }

    private func stops(_ why: LockCode.Stop, _ change: @escaping (Rig) -> Void, file: StaticString = #filePath, line: UInt = #line) {
        let rig = Rig(at: 2)
        var t = 0.0
        rig.onStep = { r in
            guard r.levels.count == 2 && t == 0 else { return }   // +3 and +2 are sent, the code is half done
            t = r.now
            change(r)
        }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, why, file: file, line: line)
        XCTAssertEqual(rig.levels, [3, 2, 1, 0], file: file, line: line)
        XCTAssertTrue(r!.codes.isEmpty, file: file, line: line)
    }

    func testWhatStopsIt() {
        stops(.block(.moving)) { r in r.mph = 1; r.code.speed(mph: 1, from: .display, at: r.now) }
        stops(.block(.rise)) { r in r.mA = -400; r.code.battery(mA: -400, at: r.now) }
        stops(.block(.charging)) { r in r.mA = 900; r.code.battery(mA: 900, at: r.now) }
        stops(.block(.wheelieOpen)) { $0.bike.isWheelieOpen = true }
        stops(.left) { $0.code.stop(.left) }
        stops(.cancelled) { $0.code.stop(.cancelled) }
    }

    func testSilenceStopsIt() {
        for quiet in [true, false] {
            let rig = Rig(at: 0)
            rig.onStep = { r in if r.levels.count == 1 { if quiet { r.mph = nil } else { r.mA = nil } } }
            let r = rig.run(.unlock)
            XCTAssertEqual(r?.stop, .block(quiet ? .speedUnknown : .batteryUnknown))
            XCTAssertEqual(rig.levels, [1, 2, 1, 0])
            XCTAssertEqual(r?.mayBeCapped, true, "from 1 to 2 and down again is the cap code")
        }
    }

    /// Its own open write does not stop it: the link reports one while the app waits.
    func testItsOwnWriteDoesNotStopIt() {
        let rig = Rig(at: 2)
        rig.onStep = { $0.bike.isLevelOpen = $0.code.isRunning }
        XCTAssertNil(rig.run(.unlock)?.stop)
    }

    func testAssistThatStartsGetsTheLevel() {
        let rig = Rig(at: 2)
        rig.onStep = { if $0.levels.count == 2 { $0.bike.isAssistActive = true } }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .block(.assist))
        XCTAssertEqual(rig.levels, [3, 2], "nothing is sent beside the assist")
        XCTAssertEqual(r?.isAtZero, false)
    }

    func testALostLinkSendsNothingMore() {
        let rig = Rig(at: 2)
        rig.onStep = { if $0.levels.count == 3 { $0.bike.isReady = false } }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .block(.notConnected))
        XCTAssertEqual(rig.levels, [3, 2, 3])
        XCTAssertTrue(r!.lines.contains { $0.contains("may not be at level 0") })
        XCTAssertNil(rig.code.level)
    }

    func testAWriteThatIsRefusedGoesDown() {
        let rig = Rig(at: 2)
        rig.answer = { n, _ in n == 3 ? .failed : .confirmed }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .failed(3))
        XCTAssertEqual(rig.levels, [3, 2, 3, 1, 0])
        XCTAssertEqual(r?.levels, [3, 2, 1, 0], "only what was confirmed")
    }

    func testAWayDownThatIsRefusedThreeTimesEndsIt() {
        let rig = Rig(at: 2)
        rig.answer = { n, _ in n >= 6 ? .failed : .confirmed }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .failed(2))
        XCTAssertEqual(rig.levels, [3, 2, 3, 4, 3, 2, 2, 2], "three times, then no more")
        XCTAssertEqual(r?.isAtZero, false)
        XCTAssertEqual(r?.codes, [.unlock])
    }

    /// An unlocked bike must not stay at +4 because one write of the way down was refused.
    func testOneOrTwoRefusalsOnTheWayDownDoNotLeaveItAt4() {
        for stops in [false, true] {
            for refused in [[5], [5, 6], [5, 7]] {
                let rig = Rig(at: 2)
                rig.answer = { n, _ in refused.contains(n) ? .failed : .confirmed }
                if stops { rig.onStep = { if $0.levels.count == 4 { $0.code.stop(.cancelled) } } }   // +4 is on its way
                let r = rig.run(.unlock)
                XCTAssertEqual(rig.levels.last, 0, "\(refused)")
                XCTAssertEqual(rig.confirmed.map(\.level).suffix(4), [3, 2, 1, 0])
                XCTAssertEqual(r?.isAtZero, true)
            }
        }
    }

    /// The old level comes back once more on the way down, and stays: from there it goes down again.
    func testAStaleReportOnTheWayDownDoesNotLeaveItAt4() {
        let rig = Rig(at: 2)
        var done = false
        rig.onStep = { r in
            if r.levels.count == 4 { r.code.stop(.cancelled) }
            guard !done, r.confirmed.count == 5 else { return }
            done = true
            r.code.reported(4, now: r.now)   // the app just left it
        }
        let r = rig.run(.unlock)
        XCTAssertEqual(rig.levels, [3, 2, 3, 4, 3, 3, 2, 1, 0])
        XCTAssertEqual(r?.stop, .cancelled)
        XCTAssertEqual(r?.isAtZero, true)
    }

    /// The report from before the first step stays, but the step was confirmed: nobody knows if it is at 0.
    func testZeroThatTheAppJustLeftIsNotCertain() {
        let rig = Rig(at: 0)
        var done = false
        rig.onStep = { r in
            guard !done, r.confirmed.count == 1 else { return }
            done = true
            r.code.reported(0, now: r.now)
        }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .changed)
        XCTAssertEqual(r?.isAtZero, false)
    }

    func testALinkThatEndsRightAfterAnErrorMakesThatLevelUncertain() {
        let rig = Rig(at: 0)
        rig.answer = { _, _ in .failed }
        rig.onStep = { if $0.levels.count == 1 && !$0.code.isRunning { $0.bike.isReady = false } }
        XCTAssertEqual(rig.run(.unlock)?.isAtZero, false, "+1 may have arrived")
        let other = Rig(at: 0)
        other.answer = { n, _ in n == 4 ? .failed : .confirmed }
        other.onStep = { r in
            if r.levels.count == 2 { r.code.stop(.cancelled) }
            if r.levels.count == 4 && r.confirmed.count == 3 && r.now > r.sent[3].t + 0.08 { r.bike.isReady = false }
        }
        let r = other.run(.unlock)
        XCTAssertEqual(r?.stop, .block(.notConnected))
        XCTAssertEqual(r?.mayBeCapped, true)
        XCTAssertEqual(r?.isAtZero, false)
    }

    // MARK: The bike is at the level that was asked for, but not by a confirmed write

    private enum Way: CaseIterable { case byHand, refusedReportedFirst, refusedReportedAfter }

    /// At every step of every code, from every level: the display's button is quicker than the write, which the link then does
    /// not send any more, or the bike refuses the write and takes the level all the same.
    func testTheWayDownStartsWhereTheBikeSaysItIs() {
        for goal in LockCode.Goal.allCases {
            for from in 0...4 {
                let whole = Rig(at: from)
                whole.run(goal)
                for n in 1...whole.sent.count {
                    for way in Way.allCases {
                        let what = "\(goal) from \(from), write \(n), \(way)"
                        let rig = Rig(at: from)
                        var late: (level: Int, t: Double)?
                        rig.answer = { [unowned rig] k, level in
                            // Like the link: one step from where the bike is, or it does not write.
                            guard k == n else { return abs(level - rig.real) == 1 ? .confirmed : .notSent }
                            rig.real = level
                            if way == .refusedReportedAfter { late = (level, rig.now + 0.15) } else { rig.code.reported(level, now: rig.now) }
                            return way == .byHand ? .notSent : .failed
                        }
                        rig.onStep = { r in
                            guard let l = late, r.now >= l.t else { return }
                            late = nil
                            r.code.reported(l.level, now: r.now)
                        }
                        let r = rig.run(goal)!
                        XCTAssertEqual(rig.real, 0, "\(what): sent \(rig.levels)")
                        XCTAssertEqual(r.isAtZero, true, what)
                        XCTAssertEqual(r.stop, way == .byHand ? .changed : .failed(whole.levels[n - 1]), what)
                        // Only down from there.
                        for (a, b) in zip(rig.sent.dropFirst(n - 1), rig.sent.dropFirst(n)) { XCTAssertEqual(b.level, a.level - 1, what) }
                        let made = rig.controller(after: [from]).made
                        if goal != .lock { XCTAssertFalse(made.contains(.lock), what) }
                    }
                }
            }
        }
    }

    /// A refusal that was taken all the same is a step down, so it does not count towards giving up.
    func testEveryWriteRefusedAndTakenStillEndsAt0() {
        for first in 1...8 {
            let rig = Rig(at: 2)
            rig.answer = { [unowned rig] n, level in
                guard n >= first else { return .confirmed }
                rig.real = level
                rig.code.reported(level, now: rig.now)
                return .failed
            }
            XCTAssertEqual(rig.run(.unlock)?.isAtZero, true, "from write \(first)")
            XCTAssertEqual(rig.real, 0, "from write \(first)")
        }
    }

    /// Whatever ends it above 0, the report says which level the bike reported last.
    func testAnEndAbove0NamesTheLevel() {
        let rig = Rig(at: 2)
        rig.answer = { n, _ in n >= 5 ? .failed : .confirmed }   // no way down from +4
        let r = rig.run(.unlock)!
        XCTAssertEqual(r.lastLevel, 4)
        XCTAssertTrue(r.lines.contains("The bike may not be at level 0: the last it reported is +4. Look at its display and go down to 0 first."), "\(r.lines)")

        let lost = Rig(at: 2)
        lost.onStep = { if $0.levels.count == 5 { $0.bike.isReady = false } }
        XCTAssertEqual(lost.run(.unlock)?.lastLevel, 4, "also when the link is gone")

        let none = Rig(at: 3)
        none.onStep = { r in
            r.bike.isAssistActive = r.code.isRunning
            r.code.link(r.bike, now: r.now)
        }
        XCTAssertEqual(none.run(.unlock)?.lines.last, "No level was sent, so the app has changed nothing. The bike is at +3.")
    }

    // MARK: A link that has to wait for its turn

    func testThePaceCountsFromTheRealWrite() {
        for goal in LockCode.Goal.allCases {
            for wait in [0.1, 0.3, 0.4] {
                let rig = Rig(at: 2)
                rig.queue = { $0 % 3 == 1 ? wait : 0 }
                XCTAssertNil(rig.run(goal)?.stop, "\(goal), \(wait)")
                for (a, b) in zip(rig.wrote, rig.wrote.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(b.t - a.t, 0.5 - 1e-6, "\(goal), \(wait)")
                }
            }
        }
    }

    /// Nothing was written, so the same level is asked for again, twice.
    func testALevelThatWasNotWrittenIsAskedForAgain() {
        for goal in LockCode.Goal.allCases {
            let rig = Rig(at: 2)
            rig.answer = { n, _ in n == 3 || n == 4 ? .notSent : .confirmed }
            let r = rig.run(goal)
            XCTAssertNil(r?.stop, "\(goal)")
            XCTAssertEqual(rig.controller(after: [2]).made.contains(.unlock), goal != .lock)
            XCTAssertEqual(rig.confirmed.map(\.level), goal == .unlock ? [3, 2, 3, 4, 3, 2, 1, 0]
                : goal == .lock ? [1, 0, 1, 2, 3, 4, 3, 2, 1, 0] : [3, 2, 3, 4, 3, 2, 1, 0, 1, 2, 1, 0])
        }
    }

    func testAClimbThatHasToWaitTooLongTurnsBack() {
        let rig = Rig(at: 0)
        rig.queue = { $0 == 2 ? 0.4 : 0 }
        rig.answer = { n, _ in (3...4).contains(n) ? .notSent : .confirmed }
        rig.ack = { _, _ in 0.4 }
        let r = rig.run(.lock)
        if let four = rig.confirmed.first(where: { $0.level == 4 }) {
            XCTAssertTrue(r?.stop == .tooSlow || four.t - rig.sent[0].t <= 3.5)
        } else { XCTAssertEqual(r?.stop, .tooSlow) }
        XCTAssertEqual(rig.confirmed.last?.level, 0)
    }

    // MARK: Amps

    func testTheHeadlightMayBeOn() {
        for mA in [0, -300, -1000] {
            let rig = Rig(at: 2)
            rig.mA = mA
            rig.wait(1.3)
            XCTAssertEqual(rig.code.blocks(rig.now), [], "\(mA)")
            // What it gave at the start is no reason to stop, nor is a little more.
            rig.onStep = { if $0.levels.count == 2 { $0.mA = mA - 390 } }
            XCTAssertNil(rig.run(.unlock)?.stop, "\(mA)")
        }
    }

    func testARiseOf400MilliampsStops() {
        for mA in [0, -300, -900] {
            let rig = Rig(at: 2)
            rig.mA = mA
            rig.wait(1.3)
            rig.onStep = { r in
                guard r.levels.count == 2, r.mA == mA else { return }
                r.mA = mA - 400
                r.code.battery(mA: mA - 400, at: r.now)
            }
            XCTAssertEqual(rig.run(.unlock)?.stop, .block(.rise), "\(mA)")
            XCTAssertEqual(rig.levels, [3, 2, 1, 0])
        }
    }

    func testNoAnswerSendsNothingMore() {
        for n in 1...8 {
            let rig = Rig(at: 2)
            rig.ack = { k, _ in k == n ? 3 : 0.06 }
            rig.answer = { k, _ in k == n ? .noAnswer : .confirmed }
            let r = rig.run(.unlock)
            let all = [3, 2, 3, 4, 3, 2, 1, 0]
            XCTAssertEqual(rig.levels, Array(all.prefix(n)))
            XCTAssertEqual(r?.stop, .noAnswer(all[n - 1]))
            XCTAssertEqual(r?.levels, Array(all.prefix(n - 1)))
            XCTAssertEqual(r?.isAtZero, false)
            XCTAssertTrue(r!.lines.contains { $0.contains("nothing more was sent") }, "\(r!.lines)")
        }
    }

    /// The page goes on showing how it ended. A late answer changes what it says about that level, and nothing else.
    func testALateAnswerIsTold() {
        let rig = Rig(at: 2)
        rig.answer = { k, _ in k == 1 ? .noAnswer : .confirmed }
        var r = rig.run(.unlock)!
        let before = r.lines
        XCTAssertEqual(before[0], "No answer for +3, so nothing more was sent.")
        r.heardLate(false)
        XCTAssertEqual(r.lines, before)
        r.heardLate(true)
        XCTAssertEqual(r.lines[0], "The answer for +3 came too late, so nothing more was sent.")
        XCTAssertFalse(r.lines.contains { $0.contains("stays off") }, "it is back")
        XCTAssertEqual(r.levels, [3])
        var other = report(.unlock, .cancelled)
        other.heardLate(true)
        XCTAssertEqual(other, report(.unlock, .cancelled))
    }

    func testNoAnswerOnTheWayDownFromAStop() {
        let rig = Rig(at: 2)
        rig.onStep = { if $0.levels.count == 1 { $0.code.stop(.cancelled) } }
        rig.answer = { k, _ in k == 2 ? .noAnswer : .confirmed }
        let r = rig.run(.unlock)
        XCTAssertEqual(rig.levels, [3, 2])
        XCTAssertEqual(r?.stop, .noAnswer(2))
    }

    /// The link did not write it, because something else was open. Nothing was sent, so it can be asked again on the way down.
    func testALinkThatIsBusy() {
        let rig = Rig(at: 2)
        rig.answer = { _, _ in .notSent }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .busy)
        XCTAssertEqual(r?.levels, [])
        XCTAssertEqual(rig.levels, [3, 3, 3, 1, 1, 1], "asked three times each way, and nothing was written")
    }

    func testALateAnswerIsHeardAfterTheEnd() {
        let rig = Rig(at: 2)
        rig.answer = { k, _ in k == 1 ? .noAnswer : .confirmed }
        rig.run(.unlock)
        rig.code.reported(3, now: rig.now)
        rig.code.written(.confirmed, now: rig.now, took: 0)
        rig.step()
        XCTAssertFalse(rig.code.isRunning)
        XCTAssertEqual(rig.levels, [3])
    }

    // MARK: The display's own buttons

    func testALevelFromTheDisplayStopsIt() {
        for (new, way) in [(4, [3, 2, 3, 2, 1, 0]), (0, [3, 2]), (1, [3, 2, 0])] {
            let rig = Rig(at: 2)
            var done = false
            rig.onStep = { r in
                guard !done, r.confirmed.count == 2 else { return }
                done = true
                r.code.reported(new, now: r.now)
            }
            let r = rig.run(.unlock)
            XCTAssertEqual(r?.stop, .changed)
            XCTAssertEqual(rig.levels, way, "\(new)")
        }
    }

    func testALevelFromTheDisplayDuringAWrite() {
        let rig = Rig(at: 2)
        rig.ack = { _, _ in 0.3 }
        var done = false
        rig.onStep = { r in
            guard !done, r.levels.count == 2 else { return }
            done = true
            r.code.reported(0, now: r.now)
        }
        XCTAssertEqual(rig.run(.unlock)?.stop, .changed)
        XCTAssertFalse(rig.levels.contains(4))
    }

    /// The last report from before a step can come after its answer. Nothing is sent until the bike says the right level.
    func testAReportThatIsJustLate() {
        let rig = Rig(at: 2)
        rig.ack = { _, _ in 0.3 }
        var until = 0.0
        rig.onStep = { r in
            if r.confirmed.count == 1 && until == 0 {
                until = r.now + 0.3
                r.code.reported(2, now: r.now)
            } else if until > 0 && r.now >= until && r.code.level == 2 && r.confirmed.count == 1 {
                r.code.reported(3, now: r.now)
            }
        }
        let r = rig.run(.unlock)
        XCTAssertNil(r?.stop)
        XCTAssertGreaterThanOrEqual(rig.sent[1].t, until)
        XCTAssertGreaterThan(until, rig.sent[0].t + LockCode.pace)
    }

    func testTheStepBeforeThatStaysIsTheDisplaysButton() {
        let rig = Rig(at: 2)
        var done = false
        rig.onStep = { r in
            guard !done, r.confirmed.count == 3 else { return }
            done = true
            r.code.reported(2, now: r.now)   // was 3
        }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .changed)
        XCTAssertEqual(rig.levels, [3, 2, 3, 1, 0])
    }

    /// Down to 1 and on to 0 by hand, faster than the half second of doubt: with the levels before it that is the cap code.
    func testEveryLevelTheDisplaySaysCountsForTheCap() {
        let rig = Rig(at: 0)
        var at = 0.0
        rig.onStep = { r in
            if at == 0 && r.confirmed.count == 2 {
                at = r.now
                r.code.reported(1, now: r.now)
            } else if at > 0 && r.now > at + 0.3 && r.code.level == 1 { r.code.reported(0, now: r.now) }
        }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .changed)
        XCTAssertEqual(r?.mayBeCapped, true)
    }

    func testAPersonWhoGoesOnPressingIsLeftAlone() {
        let rig = Rig(at: 2)
        var last = 0.0
        rig.onStep = { r in
            guard r.confirmed.count >= 2, r.now - last > 0.7, r.now > 0 else { return }
            last = r.now
            r.code.reported(4, now: r.now)
        }
        let r = rig.run(.unlock)
        XCTAssertEqual(r?.stop, .changed)
        XCTAssertLessThanOrEqual(rig.levels.count, 8, "it does not go on for ever")
        XCTAssertEqual(r?.isAtZero, false)
    }

    // MARK: Words

    func testThePageSaysWhereTheBikeIsNow() {
        let bad = report(.unlock, .block(.notConnected), levels: [3, 2, 3, 4], codes: [.unlock], atZero: false)
        XCTAssertNil(bad.now(level: nil))
        XCTAssertNil(report(.unlock, .failed(3), atZero: false).now(level: 4), "the report has just said that")
        XCTAssertEqual(report(.unlock, .failed(3), atZero: false).now(level: 3), "The bike says that it is at +3 now.")
        XCTAssertEqual(bad.now(level: 4), "The bike says that it is at +4 now.")
        XCTAssertEqual(bad.now(level: 0), "The bike says that it is at 0 now.")
        XCTAssertNil(report(.unlock, .cancelled).now(level: 0), "that is what everybody expects")
        XCTAssertEqual(report(.unlock, .cancelled).now(level: 2), "The bike says that it is at +2 now.")
    }

    func testWhenTheBikeMayBeLocked() {
        XCTAssertTrue(report(.lock, nil, levels: [1, 0, 1, 2, 3, 4, 3, 2, 1, 0], codes: [.lock]).mayBeLocked)
        XCTAssertTrue(report(.lock, .tooSlow, levels: [1, 2, 3, 4, 3, 2, 1, 0]).mayBeLocked, "between 3.5 and 4 s")
        XCTAssertTrue(report(.lock, .noAnswer(4), levels: [1, 2, 3]).mayBeLocked)
        XCTAssertFalse(report(.lock, .cancelled, levels: [1, 2, 1, 0]).mayBeLocked)
        XCTAssertFalse(report(.unlock, nil, levels: [3, 2, 3, 4, 3, 2, 1, 0], codes: [.unlock]).mayBeLocked)
    }

    private func report(_ goal: LockCode.Goal, _ stop: LockCode.Stop?, levels: [Int] = [3, 2, 1, 0], codes: Set<LevelCode> = [],
                        capped: Bool = false, atZero: Bool = true) -> LockCode.Report {
        LockCode.Report(goal: goal, stop: stop, levels: levels, codes: codes, mayBeCapped: capped, isAtZero: atZero, lastLevel: atZero ? 0 : 4,
                        isUntouched: levels.isEmpty)
    }

    func testWhatItSaysWhenAllWasSent() {
        let check = "The bike does not say if it is locked. Check at level 0, on level ground: open the throttle slowly."
        let a = report(.unlock, nil, codes: [.unlock])
        XCTAssertEqual(a.title, "Unlock code sent.")
        XCTAssertEqual(a.lines, [check])
        let b = report(.lock, nil, codes: [.lock])
        XCTAssertEqual(b.title, "Lock code sent.")
        XCTAssertEqual(b.lines, [check + " A locked bike gives nothing."])
        let c = report(.unlockCapped, nil, codes: [.unlock, .cap])
        XCTAssertEqual(c.title, "Unlock and cap codes sent.")
        XCTAssertEqual(c.lines, [check, "The bike does not report the cap. Check your speed on GPS."])
    }

    /// Over the level control, when the page is gone: no more than three lines on the small phone, with "OK" beside them.
    func testTheShortFormFitsAboveTheCaliper() {
        XCTAssertEqual(report(.unlock, nil, codes: [.unlock]).short,
                       "Unlock code sent. The bike does not say if it is locked. Check at level 0, on level ground: open the throttle slowly.")
        XCTAssertEqual(report(.unlock, .noAnswer(3)).short, "Stopped. No answer for +3. The bike may or may not be locked. "
            + "If the level control stays off, tap Disconnect, then Reconnect.", "true before and after another connection")
        XCTAssertEqual(report(.unlock, .cancelled, levels: []).short, "Stopped. You cancelled. No level was sent, so the app has changed nothing.")
        XCTAssertEqual(report(.unlock, .cancelled).short, "Stopped. You cancelled. The bike may or may not be locked. The page \"Lock and speed cap\" says more.")
        for goal in LockCode.Goal.allCases {
            for stop in stops.map(Optional.init) + [nil] {
                let words = report(goal, stop).short.split(separator: " ").map { FontWidths.width(String($0), 17 * 1.12, "Medium") }
                let lines = LineBreaks.lines(words, space: LineBreaks.space * 17 * 1.12, width: 375 - 36 - 16 - 22)
                XCTAssertLessThanOrEqual(lines.count, 3, report(goal, stop).short)
            }
        }
    }

    private var stops: [LockCode.Stop] {
        // Too much power is only a reason not to start. A run stops when it rises.
        LockCode.Block.examples.filter { $0 != .power }.map { .block($0) } + [.cancelled, .left, .changed, .busy, .tooSlow, .failed(3), .noAnswer(4)]
    }

    func testAStopSaysWhatWasSentAndClaimsNothing() {
        for goal in LockCode.Goal.allCases {
            for stop in stops {
                let r = report(goal, stop, atZero: false)
                XCTAssertEqual(r.title, "Stopped.")
                let all = r.lines.joined(separator: " ")
                XCTAssertTrue(all.contains("Levels sent: +3, +2, +1, 0."), all)
                XCTAssertTrue(all.contains("may or may not be locked") || all.contains("did not lock"), all)
                XCTAssertTrue(all.contains("may not be at level 0"), all)
            }
            let none = report(goal, .cancelled, levels: [])
            XCTAssertEqual(none.lines, ["You cancelled.", "No level was sent, so the app has changed nothing."])
        }
        XCTAssertTrue(report(.unlockCapped, .cancelled, codes: [.unlock]).lines
            .contains("The whole unlock code was entered. The cap code was not."))
        // Not when it may have been set after all.
        XCTAssertTrue(report(.unlockCapped, .cancelled, codes: [.unlock], capped: true).lines.contains("The whole unlock code was entered."))
        XCTAssertTrue(report(.unlock, .noAnswer(3)).lines.contains("The level control stays off until the bike answers. To get it back sooner, "
            + "tap Disconnect, then Reconnect."))
        XCTAssertEqual(LockCode.Stop.changed.words, "The bike reported another level than the one sent.")
        XCTAssertEqual(LockCode.Block.power.words, "The battery gives too much power for a standing bike. It has to be 1\u{00A0}A or less. "
            + "Switch the lights off if they are on.")
        XCTAssertTrue(report(.unlock, .cancelled, capped: true).lines.contains { $0.contains("20 mph cap") })
    }

    /// A write without an answer, or with an error, can have reached the bike.
    func testNothingHasChangedIsOnlySaidWhenItIsSo() {
        for (answer, isUntouched) in [(LockCode.Answer.noAnswer, false), (.failed, false), (.notSent, true)] {
            for cancels in [false, true] {
                let rig = Rig(at: 2)
                rig.answer = { _, _ in answer }
                if cancels { rig.onStep = { if $0.levels.count == 1 { $0.code.stop(.cancelled) } } }
                let r = rig.run(.unlock)
                XCTAssertEqual(r?.levels, [])
                XCTAssertEqual(r?.isUntouched, isUntouched, "\(answer)")
                XCTAssertEqual(r!.lines.contains { $0.contains("has changed nothing") }, isUntouched)
            }
        }
        let rig = Rig(at: 0)
        rig.ack = { _, _ in 1 }
        rig.onStep = { if $0.levels.count == 1 { $0.bike.isReady = false } }
        XCTAssertEqual(rig.run(.unlock)?.isUntouched, false, "it was on its way")
    }

    func testACapWhoseLastLevelHadNoAnswerIsTold() {
        let rig = Rig(at: 0)
        rig.answer = { n, _ in n == 4 ? .noAnswer : .confirmed }
        rig.onStep = { if $0.levels.count == 2 { $0.code.stop(.cancelled) } }
        let r = rig.run(.unlock)
        XCTAssertEqual(rig.levels, [1, 2, 1, 0])
        XCTAssertEqual(r?.levels, [1, 2, 1])
        XCTAssertEqual(r?.mayBeCapped, true)
    }

    /// The bike was at 0 all the time: no level of a cap was entered.
    func testACancelAtZeroSetsNoCap() {
        let rig = Rig(at: 0)
        rig.onStep = { $0.code.stop(.cancelled) }
        let r = rig.run(.lock)
        XCTAssertEqual(rig.levels, [])
        XCTAssertEqual(r?.mayBeCapped, false)
    }

    func testAllWordsAreShortAndPlain() {
        var all = LockCode.Block.examples.map(\.words) + LockCode.Goal.allCases.flatMap { [$0.name, $0.path] }
        for goal in LockCode.Goal.allCases {
            for stop in stops { all += report(goal, stop, capped: true, atZero: false).lines }
        }
        for text in all {
            XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
            XCTAssertFalse(text.isEmpty)
            for part in text.split(separator: ". ") { XCTAssertLessThanOrEqual(part.split(separator: " ").count, 18, text) }
        }
        XCTAssertEqual(Set(LockCode.Block.examples.map(\.words)).count, LockCode.Block.examples.count, "each has its own words")
    }

    func testWhatIsGoingOn() {
        let rig = Rig(at: 0)
        XCTAssertNil(rig.code.progress(rig.now))
        XCTAssertTrue(rig.code.start(.unlock, now: rig.now))
        rig.step()
        XCTAssertEqual(rig.code.progress(rig.now)?.words, "Sending +1")
        XCTAssertEqual(rig.code.progress(rig.now)?.canCancel, true)
        while rig.confirmed.count < 2 { rig.step() }
        rig.wait(0.3)
        XCTAssertTrue(rig.code.progress(rig.now)!.words.hasPrefix("Waiting at +2"), rig.code.progress(rig.now)!.words)
        while rig.confirmed.count < 6 { rig.step() }
        XCTAssertEqual(rig.code.progress(rig.now)?.words, "Code sent. Going down to 0")
        XCTAssertEqual(rig.code.progress(rig.now)?.canCancel, false)
    }

    func testThePageShowsWhatIsLeftToDo() {
        let rig = Rig(at: 2)
        XCTAssertTrue(rig.code.start(.lock, now: rig.now))
        rig.step()
        rig.code.stop(.cancelled)
        XCTAssertEqual(rig.code.progress(rig.now)?.words, "Stopped. Going down to 0")
        XCTAssertEqual(rig.code.progress(rig.now)?.canCancel, false)
    }
}
