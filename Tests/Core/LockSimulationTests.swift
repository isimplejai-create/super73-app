import XCTest

/// Thousands of codes on a bike that misbehaves: slow, lost, late, refused and stale answers, a hand on the display's buttons,
/// a link that drops, readings that jump or stop, the assist that starts. The bike here is a model with its own idea of the
/// level; what is checked is what the app sends and what it says in the end, against where this bike really is.
/// From the review of the first version. The numbers are the same in every run.
final class LockSimulationTests: XCTestCase {
    private struct Faults {
        var name = "clean", lost = 0.0, late = 0.0, stale = 0.0, sticks = 0.0, hand = 0.0, drop = 0.0, jump = 0.0, assist = 0.0
        var refuse = 0.0, takesRefused = 0.0, cancel = 0.0, silent = 0.0, busy = 0.0
        var ack = 0.06...0.4
    }

    private struct Dice {
        var s: UInt64
        mutating func roll() -> Double {
            s &+= 0x9E37_79B9_7F4A_7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
        }
        mutating func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * roll() }
        mutating func happens(_ p: Double) -> Bool { roll() < p }
    }

    /// The controller as it was described: the last four levels that differ, and 0 to +4 within 4 s.
    private struct Controller {
        var last: [Int] = [], leftZero = -1e9, made: [String] = []
        mutating func set(_ n: Int, _ t: Double) {
            guard n != last.last else { return }
            if last.last == 0 { leftZero = t }
            last.append(n)
            if last.suffix(4) == [3, 2, 3, 4] { made.append("unlock") }
            if last.suffix(4) == [1, 2, 1, 0] { made.append("cap") }
            if n == 4 && t - leftZero < 4 { made.append("lock") }
        }
    }

    private final class Sim {
        var g: Dice
        let f: Faults, goal: LockCode.Goal, start: Int
        var t = 100.0, real: Int, controller = Controller(), code = LockCode()
        var bike = LockCode.Bike(isReady: true, build: "221122", version: .accepted)
        /// What the link knows: the last level it heard, and the write that is open.
        var known: Int, writing: Double?
        var queue: [(t: Double, n: Int, run: () -> Void)] = [], queued = 0, mainFree = 0.0
        var sends: [(level: Int, t: Double)] = [], writes: [Double] = [], isOpen = false, answered = -1e9
        var report: LockCode.Report?, endedAt = 0.0
        var isLinked = true, dropped = false, unanswered = false, usedHand = false, wasStale = false, reached = false
        /// Refused, and not taken.
        var refusals = 0
        var wrong: [String] = []

        init(seed: UInt64, goal: LockCode.Goal, start: Int, faults: Faults) {
            (g, f, self.goal, self.start, real, known) = (Dice(s: seed), faults, goal, start, start, start)
            // How the bike came to the level it is at.
            var way = [g.happens(0.5) ? 0 : 4]
            while way.last! != start || way.count < 2 {
                let n = way.last! + (g.happens(0.5) ? 1 : -1)
                if (0...4).contains(n) { way.append(n) }
            }
            code.link(bike, now: 80)
            for (i, n) in way.enumerated() {
                let at = 99.95 - Double(way.count - 1 - i) * 0.6
                controller.set(n, at)
                if at > 80 { code.reported(n, now: at) }
            }
            controller.made = []
        }

        func at(_ when: Double, _ run: @escaping () -> Void) {
            queued += 1
            queue.append((when, queued, run))
        }
        /// The main thread: in order, and a little later.
        func main(_ run: @escaping () -> Void) {
            mainFree = max(mainFree, t + g.between(0, 0.02))
            at(mainFree, run)
        }
        func hear(_ n: Int) {
            known = n
            main { if self.isLinked { self.code.reported(n, now: self.t) } }
        }
        func bikeTakes(_ n: Int) {
            reached = true
            guard real != n else { return }
            real = n
            controller.set(n, t)
            if g.happens(0.6) { at(t + g.between(0.02, 0.3)) { if self.isLinked { self.hear(self.real) } } }
        }

        func obey(_ order: LockCode.Order?) {
            switch order {
            case nil: break
            case let .over(r):
                if report != nil { wrong.append("two ends") }
                (report, endedAt) = (r, t)
            case let .send(n):
                if report != nil { wrong.append("sent after the end") }
                if unanswered { wrong.append("sent after no answer") }
                if !bike.isReady { wrong.append("sent without a link") }
                if bike.isAssistActive { wrong.append("sent beside the assist") }
                if isOpen { wrong.append("two writes open") }
                if t - answered < 0.2 - 1e-6 { wrong.append("too soon after the answer") }
                sends.append((n, t))
                isOpen = true
                write(n, turns: g.happens(f.busy) ? Int(g.between(1, 24)) : 0)
            }
        }

        /// The link waits for its turn, looks again whether it may, and writes.
        func write(_ n: Int, turns: Int) {
            at(t + (turns > 0 ? 0.02 : 0.001)) { [self] in
                guard isLinked else { return answer(.failed) }
                if turns > 20 { return at(t + 0.4) { self.answer(.notSent) } }
                if turns > 0 { return write(n, turns: turns - 1) }
                guard writing == nil, abs(n - known) == 1 else { return answer(.notSent) }
                if let last = writes.last, t - last < 0.5 - 0.021 { wrong.append("two writes too close") }
                writes.append(t)
                writing = t
                fate(n, id: t, ack: g.between(f.ack.lowerBound, f.ack.upperBound))
            }
        }

        func fate(_ n: Int, id: Double, ack: Double) {
            func isMine() -> Bool { writing == id && isLinked }
            let isLost = g.happens(f.lost), isLate = !isLost && g.happens(f.late)
            if isLost || isLate {
                if isLate || g.happens(0.5) { at(t + g.between(0.02, isLate ? 3.5 : 2)) { self.bikeTakes(n) } }
                at(t + 3) { [self] in
                    guard isMine() else { return }
                    answer(.noAnswer, took: 3)
                    if isLate { at(t + g.between(0.6, 4)) { if self.isLinked { self.writing = nil; self.hear(n) } } }
                }
            } else if g.happens(f.refuse) {
                at(t + ack) { [self] in 
                    guard isMine() else { return }
                    writing = nil
                    // Refused, and taken all the same. The report comes before the answer, or a little later.
                    if !g.happens(f.takesRefused) {
                        refusals += 1
                    } else {
                        reached = true
                        if real != n { real = n; controller.set(n, t) }
                        if g.happens(0.5) { hear(n) } else { at(t + g.between(0.01, 0.4)) { if self.isLinked { self.hear(self.real) } } }
                    }
                    answer(.failed, took: ack)
                }
            } else {
                at(t + ack * g.between(0.2, 0.95)) { self.bikeTakes(n) }
                at(t + ack) { [self] in
                    guard isMine() else { return }
                    let old = known
                    writing = nil
                    hear(n)
                    answer(.confirmed, took: ack)
                    guard g.happens(f.stale), old != n else { return }
                    wasStale = true
                    at(t + g.between(0.001, 0.15)) { [self] in
                        guard isLinked else { return }
                        hear(old)
                        if !g.happens(f.sticks) { at(t + g.between(0.02, 0.45)) { if self.isLinked { self.hear(self.real) } } }
                    }
                }
            }
        }

        func answer(_ a: LockCode.Answer, took: Double = 0) {
            let id = sends.count
            main { [self] in
                guard sends.count == id else { return }
                (isOpen, answered) = (false, t)
                if a == .noAnswer { unanswered = true }
                code.written(a, now: t, took: took)
                obey(code.tick(t))
            }
        }

        func readings() {
            guard isLinked else { return }
            if !g.happens(f.silent) { code.speed(mph: g.happens(f.jump) ? 3 : 0.2, from: .display, at: t) }
            if !g.happens(f.silent) { code.battery(mA: g.happens(f.jump) ? -1200 : -300, at: t) }
            at(t + 1.2, readings)
        }

        func run() {
            // Long enough at a standstill.
            var warm = 95.0
            while warm < 104 {
                code.speed(mph: 0, from: .display, at: warm)
                code.battery(mA: -300, at: warm)
                warm += 1
            }
            t = 104
            guard code.start(goal, now: t) else { return wrong.append("no start: \(code.blocks(t))") }
            at(t + g.between(0, 1.2), readings)
            if g.happens(f.hand) {
                for _ in 0..<(g.happens(0.5) ? 1 : 3) {
                    at(t + g.between(0, 9)) { [self] in
                        let n = real + (g.happens(0.5) ? 1 : -1)
                        guard (0...4).contains(n), report == nil else { return }
                        usedHand = true
                        real = n
                        controller.set(n, t)
                        at(t + g.between(0.03, 0.2)) { if self.isLinked { self.hear(self.real) } }
                    }
                }
            }
            if g.happens(f.drop) {
                at(t + g.between(0, 9)) { [self] in
                    guard report == nil else { return }
                    dropped = true
                    isLinked = false
                    // The link says first that the write failed, and then that it is gone.
                    if writing != nil { answer(.failed) }
                    main { [self] in
                        bike.isReady = false
                        code.link(bike, now: t)
                        obey(code.tick(t))
                    }
                }
            }
            if g.happens(f.assist) {
                at(t + g.between(0, 9)) { [self] in
                    bike.isAssistActive = true
                    code.link(bike, now: t)
                    obey(code.tick(t))
                }
            }
            if g.happens(f.cancel) { at(t + g.between(0, 9)) { self.code.stop(.cancelled) } }

            let end = t + 60
            var tick = t
            while t < end && (report == nil || t < endedAt + 5) {
                while let i = queue.indices.filter({ queue[$0].t <= t }).min(by: { (queue[$0].t, queue[$0].n) < (queue[$1].t, queue[$1].n) }) {
                    queue.remove(at: i).run()
                }
                if t >= tick {
                    tick = t + 0.05
                    obey(code.tick(t))
                }
                t += 0.01
            }
            queue = []   // they hold on to this
            judge()
        }

        func judge() {
            guard let r = report else { return wrong.append("never ends") }
            let made = Set(controller.made), says = r.lines.joined(separator: " ")
            let want: Set<String> = goal == .lock ? ["lock"] : goal == .unlock ? ["unlock"] : ["unlock", "cap"]
            // With a hand on the display's buttons, or a report that is wrong for ever, nobody can know everything.
            let isKnown = !usedHand && !wasStale
            if r.stop == nil && !usedHand && !want.isSubset(of: made) { wrong.append("said to be sent, and was not") }
            if r.stop == nil && r.isAtZero && !usedHand && real != 0 { wrong.append("sent, and not at 0") }
            if !usedHand && real != 0 && !says.contains("may not be at level 0") && !r.isUntouched { wrong.append("not at 0, and not told") }
            if !usedHand && made.contains("cap") && !r.mayBeCapped && !r.codes.contains(.cap) { wrong.append("a cap that is not told") }
            if says.contains("The cap code was not") && made.contains("cap") && isKnown { wrong.append("says that the cap code was not entered") }
            if isKnown && goal != .lock && made.contains("lock") { wrong.append("locked by accident") }
            if isKnown && goal == .lock && made.contains("unlock") { wrong.append("unlocked by accident") }
            if r.isUntouched && reached { wrong.append("says that nothing has changed") }
            if real == 4 && !dropped && !unanswered && !bike.isAssistActive && !usedHand && refusals < 3 { wrong.append("left at +4") }
        }
    }

    private func check(_ f: Faults, _ count: Int = 40, file: StaticString = #filePath, line: UInt = #line) {
        var found: [String: String] = [:], complete = 0
        for goal in LockCode.Goal.allCases {
            for start in 0...4 {
                for i in 0..<count {
                    let seed = UInt64(i) * 7919 + UInt64(start) * 131 + UInt64(goal.name.count) * 1_000_003
                    let sim = Sim(seed: seed, goal: goal, start: start, faults: f)
                    sim.run()
                    if sim.report?.stop == nil { complete += 1 }
                    for w in sim.wrong where found[w] == nil {
                        found[w] = "\(goal) from \(start), seed \(seed): sent \(sim.sends.map(\.level)), bike at \(sim.real), \(String(describing: sim.report))"
                    }
                }
            }
        }
        for (what, how) in found.sorted(by: { $0.key < $1.key }) { XCTFail("\(f.name): \(what). \(how)", file: file, line: line) }
        if f.name == "clean" || f.name == "stale" { XCTAssertEqual(complete, 15 * count, file: file, line: line) }
    }

    func testClean() { check(Faults()) }
    func testSlow() { check(Faults(name: "slow", ack: 0.06...0.9)) }
    func testBusy() { check(Faults(name: "busy", busy: 0.4)) }
    func testLost() { check(Faults(name: "lost", lost: 0.15, late: 0.15)) }
    func testStale() { check(Faults(name: "stale", stale: 0.3)) }
    func testStaleForEver() { check(Faults(name: "stale for ever", stale: 0.3, sticks: 0.6)) }
    func testHand() { check(Faults(name: "hand", hand: 1)) }
    func testDrop() { check(Faults(name: "drop", drop: 1)) }
    func testReadings() { check(Faults(name: "readings", jump: 0.15, cancel: 0.5, silent: 0.2)) }
    func testAssist() { check(Faults(name: "assist", assist: 1, refuse: 0.15)) }
    func testRefused() { check(Faults(name: "refused", refuse: 0.1, cancel: 0.3)) }
    func testRefusedAndTaken() { check(Faults(name: "refused and taken", refuse: 0.1, takesRefused: 1, cancel: 0.3), 100) }
    func testAllOfIt() {
        check(Faults(name: "all", lost: 0.04, late: 0.04, stale: 0.1, sticks: 0.3, hand: 0.3, drop: 0.2, jump: 0.02, assist: 0.1,
                     refuse: 0.05, takesRefused: 0.3, cancel: 0.2, silent: 0.05, busy: 0.1, ack: 0.06...0.9), 100)
    }
}
