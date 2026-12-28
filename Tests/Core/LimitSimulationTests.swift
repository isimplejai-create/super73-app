import XCTest

/// Repeats its numbers, so that a run that fails can be looked at again.
private struct Dice {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 &+ 0xD1B5_4A32_D192_ED03 }
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func chance(_ p: Double) -> Bool { next() < p }
    mutating func pick(_ n: Int) -> Int { min(n - 1, Int(next() * Double(n))) }
    mutating func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

final class LimitSimulationTests: XCTestCase {
    /// Phone, link, display and controller, 10 ms at a time.
    private struct World {
        var dice: Dice, now = 50.0
        var knock = LimitKnock(), bike = LimitKnock.Bike(isReady: true), controller = LimitController()
        var isThrottleOpen = false
        /// How often a write goes wrong, and how long an answer may take.
        var trouble = 0.0, slowest = 0.12

        /// What the display has, and what it told the controller last. It repeats its frame every 100 ms.
        private var display: Int, frame: Int
        private let phase: Int
        private var ticks = 0
        /// One write at a time: when the app hears what.
        private var write: (answer: LimitKnock.Answer, at: Double)?
        /// What is on its way to the display. The link keeps the order, also of a write that is late or arrives twice.
        private var air: [(code: Int, lands: Double)] = []
        /// So many times the display says yes to a 1 between two codes and does not take it. The app cannot know that.
        var lies = 0
        /// The version that the display has passed on, and one that is on its way.
        private(set) var told: Int?
        private var kept = 350, coming: (Int, Double)?
        private var assistNext = 0.0, assistCode = 0
        /// The link knows of ARM and of STOP at once, the app a moment later.
        private(set) var isArmed = false
        private var hearsAt = Double.infinity, stopsAt = Double.infinity

        /// Every code of the knock in the order in which the display took it, with nil where the assist or a new link stood between.
        var taken: [Int?] = []
        var ordered: [Int] = [], asks = 0
        var goals: Set<Int> = []
        var faults: [String] = []
        /// Two codes of 2 to 11 can stand side by side only when the assist writes.
        var hasAssistWritten = false
        /// Only where the display lies.
        var mayArm = false
        /// The display passes nothing on by itself.
        var isSilent = false

        init(seed: Int, rest: Int) {
            dice = Dice(seed)
            (display, frame) = (rest, rest)
            phase = dice.pick(10)
            knock.link(bike, now: now)
            for _ in 0..<200 { controller.pass(byte: rest, isThrottleOpen: false) }
            hear(350)
        }

        var step: Int { AmpLimit.step(version: told) ?? AmpLimit.full }

        private mutating func hear(_ version: Int?) {
            told = version
            knock.heard(version: version, now: now)
        }

        mutating func choose(_ step: Int) { if knock.choose(step, now: now) { goals.insert(step) } }

        mutating func pass(_ seconds: Double) { for _ in 0..<Int((seconds * 100).rounded()) { tick() } }

        mutating func tick() {
            now += 0.01
            ticks += 1
            while let next = air.first, now >= next.lands {
                air.removeFirst()
                display = next.code
                if taken.last != next.code { taken.append(next.code) }
            }
            if let w = write, now >= w.at {
                write = nil
                knock.written(w.answer, now: now)
            }
            if now >= hearsAt {
                hearsAt = .infinity
                bike.assist = isArmed ? .on : .off
                look()
            }
            if stopsAt < .infinity && write == nil && air.isEmpty && display != 0 {
                display = 0
                taken.append(nil)
                stopsAt = now + 0.3
            }
            if now >= stopsAt { (isArmed, stopsAt, hearsAt) = (false, .infinity, now + dice.between(0, 0.05)) }
            if isArmed && now >= assistNext && write == nil && air.isEmpty {
                // Its stream: k + 2 and k + 3 in turn.
                assistNext = now + 0.16
                assistCode = assistCode == 5 ? 6 : 5
                display = assistCode
                taken.append(nil)
                hasAssistWritten = true
            }
            if ticks % 10 == phase { frame = display }
            controller.pass(byte: frame, isThrottleOpen: isThrottleOpen)
            if controller.assist != .idle && !hasAssistWritten && !mayArm { faults.append("the knock armed the assist") }
            if ticks % 300 == 0, controller.version != kept {
                kept = controller.version
                if !isSilent { coming = (kept, now + dice.between(0.05, 2)) }
            }
            if let (version, at) = coming, now >= at {
                coming = nil
                if bike.isReady { hear(version) }
            }
            if ticks % 3 == 0 { look() }
            check()
        }

        mutating func look() {
            knock.link(bike, now: now)
            switch knock.tick(now) {
            case let .send(code):
                if write != nil { faults.append("two writes at once") }
                if !([0, 1].contains(code) || (3...11).contains(code)) { faults.append("code \(code)") }
                if bike.assist != .off || bike.isLockRunning || !bike.isReady { faults.append("code \(code) while it may not") }
                if AmpLimit.step(version: told) == nil { faults.append("code \(code) to an unknown firmware") }
                ordered.append(code)
                let wait = dice.between(0.01, slowest), first = max(now, air.last?.lands ?? 0)
                func land(within seconds: Double) { air.append((code, first + dice.between(0, seconds))) }
                if isArmed {
                    write = (.notSent, now + 0.01)
                } else if lies > 0 && code == 1 && ordered.dropLast().last ?? 0 > 1 {
                    lies -= 1
                    write = (.confirmed, now + wait)
                } else if dice.chance(trouble) {
                    switch dice.pick(6) {
                    case 0: write = (.failed, now + wait)
                    case 1:
                        land(within: wait)
                        write = (.failed, now + wait)
                    case 2:
                        // Even later than the app waits for an answer.
                        if dice.chance(0.6) { land(within: 3.4) }
                        write = (.noAnswer, now + 3)
                    case 3:
                        let late = dice.between(0.3, 2.9)
                        land(within: late)
                        write = (.confirmed, max(first, now + late))
                    case 4:
                        // Twice, the second time after the answer.
                        land(within: wait)
                        write = (.confirmed, air.last!.lands + 0.01)
                        air.append((code, air.last!.lands + dice.between(0, 0.3)))
                    default: write = (.notSent, now + 0.01)
                    }
                } else {
                    land(within: wait)
                    // The display answers in turn.
                    write = (.confirmed, max(now + wait, air.last!.lands))
                }
            case .ask:
                // A history read: what the controller said last.
                asks += 1
                if coming == nil { coming = (kept, now + 0.1) }
            case nil: break
            }
        }

        private mutating func check() {
            let pair = taken.suffix(2)
            if !mayArm, pair.count == 2, let a = pair.first!, let b = pair.last!, a >= 2 && b >= 2 { faults.append("\(a) and \(b) in a row") }
            if case let .on(step) = knock.status {
                if AmpLimit.version(step) != told { faults.append("it says \(step), and the bike said \(told ?? 0)") }
            }
            if case .on = knock.status, bike.assist != .off { faults.append("on beside the assist") }
        }

        mutating func arm() { if bike.isReady && !isArmed { (isArmed, assistNext, hearsAt) = (true, now, now + dice.between(0, 0.05)) } }
        /// STOP, armed or not: 0, for 0.3 s at least, before anything of the knock.
        mutating func stop() {
            guard bike.isReady && stopsAt == .infinity else { return }
            (isArmed, assistNext, stopsAt) = (true, .infinity, now + 0.3)
            hearsAt = min(hearsAt, now + dice.between(0, 0.05))
        }
        mutating func drop() {
            bike.isReady = false
            if isArmed || hearsAt < .infinity { bike.assist = isArmed ? .lost : .off }
            (isArmed, hearsAt, stopsAt) = (false, .infinity, .infinity)
            // What is under way arrives or does not, and the app hears at once that it failed.
            for next in air where dice.chance(0.5) {
                display = next.code
                if taken.last != next.code { taken.append(next.code) }
            }
            air = []
            if write != nil {
                write = nil
                knock.written(.failed, now: now)
            }
            knock.link(bike, now: now)
            hear(nil)
        }
        mutating func back() {
            guard !bike.isReady else { return }
            bike.isReady = true
            knock.link(bike, now: now)
            coming = nil
            // What the controller said last, which can be 3 s old.
            hear(kept)
        }
        mutating func restart() {
            controller = LimitController()
        }
    }

    /// Every step from every other one, with the display's byte at 0 and at 1.
    func testEveryStepArrivesFromBothRests() {
        var seed = 0
        for rest in [0, 1] {
            for from in 0...4 {
                for to in 0...4 where to != from {
                    for _ in 0..<6 {
                        seed += 1
                        var world = World(seed: seed, rest: rest)
                        world.choose(from)
                        world.pass(9)
                        XCTAssertEqual(world.knock.status, .on(from))
                        let before = world.ordered.count
                        world.choose(to)
                        world.pass(9)
                        XCTAssertEqual(world.knock.status, .on(to), "\(rest) \(from) \(to)")
                        XCTAssertEqual(Array(world.ordered[before...]), (from == 4 ? [0] : []) + [1, 7 - to, 1, 11 - to, 1] + (to == 4 ? [0] : []))
                        XCTAssertEqual(world.controller.knocks, from == 4 ? [to] : [from, to], "one knock each")
                        XCTAssertEqual(world.faults, [])
                    }
                }
            }
        }
    }

    func testAHigherStepOnlyWithTheThrottleClosed() {
        var world = World(seed: 5, rest: 0)
        world.choose(0)
        world.pass(9)
        world.isThrottleOpen = true
        world.choose(3)
        world.pass(60)
        XCTAssertEqual(world.controller.inForce, 0)
        XCTAssertEqual(world.knock.status, .throttle(0, for: 3))
        world.isThrottleOpen = false
        world.pass(6)
        XCTAssertEqual(world.knock.status, .on(3))
        // A lower one does not wait.
        world.isThrottleOpen = true
        world.choose(1)
        world.pass(9)
        XCTAssertEqual(world.knock.status, .on(1))
        XCTAssertEqual(world.faults, [])
    }

    /// As slow as the rule allows and a little slower: whatever the app takes for a whole knock is one for the controller as well.
    func testWhatTheAppTakesForWholeIsWhole() {
        var whole = 0
        for seed in 0..<1500 {
            var world = World(seed: seed, rest: seed % 2)
            world.slowest = 0.05 + 0.7 * Double(seed % 97) / 97
            let to = seed % 4
            world.choose(to)
            for _ in 0..<2500 {
                world.pass(0.01)
                guard case .waiting = world.knock.status else { continue }
                whole += 1
                XCTAssertEqual(world.controller.wanted, to, "seed \(seed), slowest \(world.slowest)")
                break
            }
            XCTAssertEqual(world.faults, [], "seed \(seed)")
        }
        XCTAssertGreaterThan(whole, 700)
    }

    /// The one case that no rule on the phone can prevent: the display says yes to the 1 between X and X + 4 and the controller never
    /// sees it. The assist arms and locks. The app gets no report, ends it with a 0, and the next choice works.
    func testALeftoverLockIsGoneBeforeTheNextTry() {
        var locked = 0
        for seed in 0..<300 {
            var world = World(seed: seed + 50_000, rest: seed % 2)
            let to = seed % 5
            // Full only from a limit.
            if to == 4 {
                world.choose(seed % 4)
                world.pass(9)
            }
            (world.mayArm, world.lies) = (true, 1)
            world.choose(to)
            world.pass(4)
            guard world.controller.assist == .locked else {
                XCTAssertEqual(world.controller.assist, .idle)
                continue
            }
            locked += 1
            // Another choice at once, or none and the app gives up by itself.
            if seed % 3 == 0 {
                world.choose((to + 1) % 4)
                world.pass(5)
            } else {
                world.pass(8)
                XCTAssertEqual(world.controller.assist, .idle, "seed \(seed)")
                world.choose(to)
                world.pass(5)
            }
            XCTAssertEqual(world.controller.assist, .idle, "seed \(seed)")
            world.pass(6)
            if seed % 3 != 0 {
                XCTAssertEqual(world.knock.status, .on(to), "seed \(seed)")
                XCTAssertEqual(world.controller.inForce, to)
            }
            XCTAssertEqual(world.faults, [])
        }
        XCTAssertGreaterThan(locked, 200)
    }

    /// The two shortest ways to a lock that nobody notices: on the way to Full, and on the way back to the step in force.
    func testALockOnTheWayToFull() {
        var locked = [0, 0]
        for seed in 0..<200 {
            var world = World(seed: seed + 70_000, rest: seed % 2)
            world.choose(0)
            world.pass(9)
            XCTAssertEqual(world.knock.status, .on(0))
            if seed % 2 == 0 {
                (world.mayArm, world.lies) = (true, 1)
                world.choose(4)
            } else {
                world.isThrottleOpen = true
                world.choose(2)
                world.pass(4)
                world.isThrottleOpen = false
                (world.mayArm, world.lies) = (true, 1)
                world.choose(0)
            }
            for _ in 0..<400 where world.controller.assist == .idle { world.pass(0.01) }
            if world.controller.assist != .idle { locked[seed % 2] += 1 }
            world.pass(12)
            XCTAssertEqual(world.controller.assist, .idle, "seed \(seed): +4 has its drive")
            XCTAssertEqual(world.faults, [])
        }
        XCTAssertGreaterThan(locked[0], 60)
        XCTAssertGreaterThan(locked[1], 60)
    }

    /// A knock, and ARM and STOP or STOP alone before its report: what the page says is what the controller has.
    func testWhatItSaysAroundTheAssistIsTrue() {
        for seed in 0..<600 {
            var world = World(seed: seed + 90_000, rest: seed % 2)
            if seed % 3 == 0 {
                world.choose(world.dice.pick(4))
                world.pass(9)
            }
            world.choose(world.dice.pick(4))
            world.pass(world.dice.between(0.5, 7))
            if seed % 2 == 0 {
                world.arm()
                world.pass(world.dice.between(0.1, 4))
            }
            world.stop()
            world.pass(0.5)
            for _ in 0..<1200 {
                world.pass(0.01)
                if case let .on(step) = world.knock.status, step != world.controller.inForce {
                    XCTFail("seed \(seed): it says \(step), and \(world.controller.inForce) is in force")
                    break
                }
            }
            guard case .on = world.knock.status else { XCTFail("seed \(seed): the doubt never ends"); continue }
            XCTAssertEqual(world.faults, [])
        }
    }

    /// The link is lost at the end of a knock, or while a higher step waits, and the display passes nothing on. What is read first after
    /// that can be from before.
    func testWhatItSaysAfterALostLinkIsTrue() {
        for seed in 0..<400 {
            var world = World(seed: seed + 110_000, rest: seed % 2)
            let raises = seed % 2 == 1
            if raises {
                world.choose(0)
                world.pass(9)
                world.isThrottleOpen = true
            }
            world.isSilent = true
            world.choose(raises ? 2 : 0)
            world.pass(raises ? world.dice.between(3, 8) : world.dice.between(2, 6))
            world.drop()
            world.isThrottleOpen = false
            world.pass(world.dice.between(0.05, 2))
            world.back()
            for _ in 0..<2000 {
                world.pass(0.01)
                if case let .on(step) = world.knock.status, step != world.controller.inForce {
                    XCTFail("seed \(seed): it says \(step), and \(world.controller.inForce) is in force")
                    break
                }
            }
            guard case .on = world.knock.status else { XCTFail("seed \(seed): the doubt never ends"); continue }
            XCTAssertEqual(world.faults, [])
        }
    }

    /// The display does not pass on what is new. Then only the app's own reading brings it.
    func testAHigherStepIsSeenWithoutAWordFromTheDisplay() {
        var world = World(seed: 7, rest: 0)
        world.choose(0)
        world.pass(9)
        world.isSilent = true
        world.choose(4)
        world.pass(14)
        XCTAssertEqual(world.controller.inForce, 4)
        XCTAssertEqual(world.knock.status, .on(4))
    }

    /// Taps, failures, late and doubled writes, late answers, lost links, ARM, lock codes, the background and restarts, at any moment.
    func testNothingBadInAnyOrder() {
        var on = 0, knocks = 0, armed = 0
        for seed in 0..<3000 {
            var world = World(seed: seed + 10_000, rest: seed % 2)
            world.trouble = [0, 0.05, 0.25, 0.6][seed % 4]
            world.slowest = [0.08, 0.3, 0.7][seed % 3]
            for _ in 0..<12 {
                switch world.dice.pick(14) {
                case 0...5: world.choose(world.dice.pick(5))
                case 6: world.isThrottleOpen.toggle()
                case 7: world.drop()
                case 8: world.arm()
                case 9: world.stop()
                case 10: world.bike.isLockRunning.toggle()
                case 11: world.bike.isAway.toggle()
                case 12: world.restart()
                default: world.back()
                }
                world.pass(world.dice.chance(0.6) ? world.dice.between(0.01, 1.2) : world.dice.between(1, 6))
            }
            XCTAssertEqual(world.faults.prefix(3), [], "seed \(seed + 10_000)")
            armed += world.hasAssistWritten ? 1 : 0
            // At peace again, whatever happened, one choice works and is told truly.
            world.trouble = 0
            world.slowest = 0.08
            world.isThrottleOpen = false
            world.back()
            world.stop()
            (world.bike.isLockRunning, world.bike.isAway) = (false, false)
            world.pass(12)
            let to = world.dice.pick(5)
            world.choose(to)
            world.pass(12)
            XCTAssertEqual(world.controller.inForce, to, "seed \(seed + 10_000)")
            XCTAssertEqual(world.controller.wanted, to, "seed \(seed + 10_000)")
            if world.knock.status == .on(to) { on += 1 }
            XCTAssertEqual(world.faults.prefix(3), [], "seed \(seed + 10_000)")
            XCTAssertTrue(Set(world.controller.knocks).isSubset(of: world.goals), "only what somebody chose")
            knocks += world.controller.knocks.count
        }
        XCTAssertGreaterThan(knocks, 2500)
        XCTAssertGreaterThan(armed, 500)
        XCTAssertEqual(on, 3000)
    }
}
