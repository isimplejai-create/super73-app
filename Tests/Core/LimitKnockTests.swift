import XCTest

/// Which code is written when, and what the page says meanwhile. The controller of LimitSimulationTests is not needed here.
final class LimitKnockTests: XCTestCase {
    /// A bike that confirms every write after `ack`.
    private struct Rig {
        var knock = LimitKnock(), now = 100.0, ack = 0.04
        var bike = LimitKnock.Bike(isReady: true)
        var sent: [(code: Int, t: Double)] = [], asked: [Double] = []
        /// What becomes of the next writes, the first one first. After that all are confirmed.
        var answers: [(LimitKnock.Answer, Double)] = []
        private var open: (LimitKnock.Answer, Double)?

        init(_ version: Int? = 350) {
            knock.link(bike, now: now)
            if let version { knock.heard(version: version, now: now) }
        }
        var codes: [Int] { sent.map(\.code) }
        var status: LimitKnock.Status { knock.status }

        mutating func pass(_ seconds: Double) {
            for _ in 0..<Int((seconds / 0.025).rounded()) {
                now += 0.025
                if let (answer, at) = open, now >= at {
                    open = nil
                    knock.written(answer, now: now)
                }
                knock.link(bike, now: now)
                switch knock.tick(now) {
                case let .send(code):
                    XCTAssertNil(open, "one at a time")
                    sent.append((code, now))
                    let (answer, after) = answers.isEmpty ? (.confirmed, ack) : answers.removeFirst()
                    open = (answer, now + after)
                case .ask: asked.append(now)
                case nil: break
                }
            }
        }
        mutating func pass(until count: Int) { for _ in 0..<2000 where sent.count < count { pass(0.025) } }
        @discardableResult mutating func choose(_ step: Int) -> Bool { knock.choose(step, now: now) }
        mutating func report(_ version: Int?) { knock.heard(version: version, now: now) }
    }

    /// Between two limits, after a knock that the bike has reported.
    private let bare = [[1, 7, 1, 11, 1], [1, 6, 1, 10, 1], [1, 5, 1, 9, 1], [1, 4, 1, 8, 1], [1, 3, 1, 7, 1]]

    /// After the start of the app, from Full, and after a knock that was cut off or not reported: 0 clears whatever the controller may
    /// have made of it.
    private var whole: [[Int]] { bare.map { [0] + $0 } }

    func testStepsVersionsAndCodes() {
        XCTAssertEqual(AmpLimit.steps, [10, 15, 20, 30, nil])
        XCTAssertEqual(AmpLimit.steps.indices.map(AmpLimit.version), [354, 353, 352, 351, 350])
        XCTAssertEqual(AmpLimit.steps.indices.map(AmpLimit.code), [7, 6, 5, 4, 3])
        for step in 0...4 { XCTAssertEqual(AmpLimit.step(version: AmpLimit.version(step)), step) }
        for other in [nil, 0, 341, 345, 346, 349, 355, 833] { XCTAssertNil(AmpLimit.step(version: other)) }
    }

    func testTheWholeCodeOfEveryStep() {
        for step in 0...4 {
            var rig = Rig(step == 4 ? 354 : 350)
            XCTAssertTrue(rig.choose(step))
            rig.pass(4)
            XCTAssertEqual(rig.codes, whole[step])
            // Each one is held for 450 ms from its answer on.
            for (a, b) in zip(rig.sent, rig.sent.dropFirst()) {
                XCTAssertGreaterThanOrEqual(b.t - a.t, 0.45 + rig.ack - 1e-6)
                XCTAssertLessThanOrEqual(b.t - a.t, 0.45 + rig.ack + 0.06)
            }
            guard step < 4 else { continue }
            rig.report(AmpLimit.version(step))
            let next = (step + 1) % 4
            rig.choose(next)
            rig.pass(4)
            XCTAssertEqual(rig.codes, whole[step] + bare[next], "from one limit to the next without the 0")
        }
    }

    func testWhatIsThereAlreadyIsNotSent() {
        for step in 0...4 {
            var rig = Rig(AmpLimit.version(step))
            XCTAssertTrue(rig.choose(step))
            rig.pass(5)
            XCTAssertEqual(rig.codes, [])
            XCTAssertEqual(rig.status, .on(step))
        }
    }

    func testOnlyABikeWithTheFirmware() {
        for version in [nil, 0, 341, 345, 346, 349, 355] {
            var rig = Rig(version)
            XCTAssertFalse(rig.choose(1))
            rig.pass(3)
            XCTAssertEqual(rig.codes, [])
            XCTAssertEqual(rig.status, version == nil ? .unread : .unsupported)
        }
    }

    // MARK: What it says

    func testALowerStep() {
        var rig = Rig()
        XCTAssertEqual(rig.status, .on(4))
        rig.choose(1)
        XCTAssertEqual(rig.status, .sending(4, to: 1))
        rig.pass(until: 6)
        XCTAssertEqual(rig.status, .sending(4, to: 1))
        rig.pass(1)
        XCTAssertEqual(rig.status, .waiting(4, for: 1))
        rig.pass(4)
        XCTAssertEqual(rig.status, .waiting(4, for: 1))
        rig.report(353)
        XCTAssertEqual(rig.status, .on(1))
    }

    func testWithoutTheReportItNeverSaysOn() {
        var rig = Rig()
        rig.choose(1)
        rig.pass(until: 6)
        let end = rig.now
        rig.pass(8)
        XCTAssertEqual(rig.status, .waiting(4, for: 1))
        rig.pass(0.6)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        XCTAssertEqual(rig.asked.count, 1, "the app asks once itself before it gives up")
        XCTAssertLessThan(rig.asked[0], end + 7)
        rig.report(350)
        XCTAssertEqual(rig.status, .unconfirmed(4), "the same number again says nothing new")
        rig.pass(60)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        XCTAssertEqual(rig.codes, whole[1] + [0], "if the bike took it for the assist's codes, the 0 ends that")
        rig.report(353)
        XCTAssertEqual(rig.status, .on(1), "late, and true all the same")
        rig.choose(0)
        rig.pass(12)
        XCTAssertEqual(rig.asked.count, 2, "once for each choice")
    }

    func testAHigherStepWaitsForTheThrottleWithoutAnEnd() {
        var rig = Rig(354)
        rig.choose(2)
        rig.pass(600)
        XCTAssertEqual(rig.status, .throttle(0, for: 2))
        XCTAssertEqual(rig.codes, whole[2])
        rig.report(352)
        XCTAssertEqual(rig.status, .on(2))
    }

    func testGoingBackWhileAHigherStepWaitsIsSent() {
        // The bike still says 10 A, but it would go to 20 as soon as the throttle is closed.
        var rig = Rig(354)
        rig.choose(2)
        rig.pass(4)
        rig.choose(0)
        rig.pass(4)
        XCTAssertEqual(rig.codes, whole[2] + whole[0])
        XCTAssertEqual(rig.status, .on(0))
    }

    func testFullFallsBackWhoeverCausedIt() {
        var rig = Rig(353)
        XCTAssertEqual(rig.status, .on(1))
        rig.report(350)
        XCTAssertEqual(rig.status, .on(4))
        // Also while a higher one waits: the bike was restarted.
        rig = Rig(354)
        rig.choose(1)
        rig.pass(4)
        rig.report(350)
        XCTAssertEqual(rig.status, .on(4))
    }

    func testARaiseThatEndsAtFullIsClearedToo() {
        // The controller says Full although 15 A was asked for: it was restarted, or it took the codes for the assist's.
        var rig = Rig(354)
        rig.choose(1)
        rig.pass(4)
        rig.report(350)
        rig.pass(2)
        XCTAssertEqual(rig.codes, whole[1] + [0])
        rig.choose(1)
        rig.pass(5)
        XCTAssertEqual(rig.codes, whole[1] + [0] + whole[1])
    }

    /// The next code of a knock only after a yes to the one before it.
    func testNothingGoesOnWithoutAYes() {
        for bad in 0...5 {
            for answer in [LimitKnock.Answer.failed, .noAnswer] {
                var rig = Rig()
                rig.answers = Array(repeating: (.confirmed, 0.04), count: bad) + Array(repeating: (answer, 0.3), count: 200)
                rig.choose(1)
                rig.pass(60)
                XCTAssertEqual(rig.codes.prefix(bad + 1), whole[1].prefix(bad + 1))
                XCTAssertEqual(Set(rig.codes.dropFirst(bad + 1)), [0], "only the 0, until there is an answer")
                XCTAssertLessThan(rig.codes.count, bad + 8)
            }
        }
    }

    // MARK: A new choice

    func testTheNewestWins() {
        for count in 1...5 {
            var rig = Rig()
            rig.choose(0)
            rig.pass(until: count)
            rig.choose(3)
            rig.choose(2)
            rig.pass(6)
            XCTAssertEqual(Array(rig.codes[count...]), whole[2], "\(count)")
            for i in count..<(rig.sent.count - 1) { XCTAssertGreaterThanOrEqual(rig.sent[i + 1].t - rig.sent[i].t, 0.45) }
        }
    }

    func testBackToWhatIsThereInTheMiddleSendsOnlyTheZero() {
        var rig = Rig()
        rig.choose(0)
        rig.pass(until: 3)
        rig.choose(4)
        XCTAssertEqual(rig.status, .on(4))
        rig.pass(5)
        XCTAssertEqual(rig.codes, [0, 1, 7, 0])
    }

    func testTheSameChoiceTwiceIsOne() {
        var rig = Rig()
        rig.choose(1)
        rig.pass(1)
        rig.choose(1)
        rig.pass(4)
        rig.choose(1)
        rig.pass(2)
        XCTAssertEqual(rig.codes, whole[1])
    }

    // MARK: When the link is bad

    func testARefusedWriteStartsOverWithAZero() {
        for bad in 0...5 {
            var rig = Rig()
            rig.answers = Array(repeating: (.confirmed, 0.04), count: bad) + [(.failed, 0.04)]
            rig.choose(1)
            rig.pass(8)
            XCTAssertEqual(rig.codes, Array(whole[1].prefix(bad + 1)) + whole[1], "\(bad)")
            // The 0 and the 1 after it are held like the others.
            for i in (bad + 1)...(bad + 2) { XCTAssertGreaterThanOrEqual(rig.sent[i + 1].t - rig.sent[i].t, 0.45 + rig.ack - 1e-6) }
            XCTAssertEqual(rig.status, .waiting(4, for: 1))
        }
    }

    func testAnAnswerThatTakesTooLongStartsOver() {
        var rig = Rig()
        rig.answers = [(.confirmed, 0.04), (.confirmed, 0.04), (.confirmed, 0.65)]
        rig.choose(1)
        rig.pass(8)
        XCTAssertEqual(rig.codes, [0, 1, 6] + whole[1])
        // Each in time, but the two together are too long for the controller.
        rig = Rig()
        rig.answers = [(.confirmed, 0.04), (.confirmed, 0.04), (.confirmed, 0.4), (.confirmed, 0.4)]
        rig.choose(1)
        rig.pass(8)
        XCTAssertEqual(rig.codes, [0, 1, 6, 1] + whole[1])
        // And when it is only just too long.
        rig = Rig()
        rig.answers = [(.confirmed, 0.04), (.confirmed, 0.04), (.confirmed, 0.3), (.confirmed, 0.3)]
        rig.choose(1)
        rig.pass(8)
        XCTAssertEqual(rig.codes, [0, 1, 6, 1] + whole[1])
    }

    func testThreeTriesAndNoMore() {
        for answer in [LimitKnock.Answer.failed, .noAnswer] {
            var rig = Rig()
            let bad = (answer, answer == .failed ? 0.05 : 3.0)
            rig.answers = (0..<3).flatMap { _ in [(.confirmed, 0.04), (.confirmed, 0.04), bad] }
            rig.choose(1)
            rig.pass(30)
            XCTAssertEqual(rig.codes, [0, 1, 6, 0, 1, 6, 0, 1, 6, 0], "the last 0 leaves nothing behind")
            XCTAssertEqual(rig.status, .unconfirmed(4))
        }
    }

    func testABusyLinkIsAskedAgainAndNotForEver() {
        var rig = Rig()
        rig.answers = Array(repeating: (.notSent, 0.02), count: 3)
        rig.choose(1)
        rig.pass(4)
        XCTAssertEqual(rig.codes, [0, 0, 0] + whole[1], "nothing was written, so the same one again")
        rig = Rig()
        rig.answers = Array(repeating: (.notSent, 0.0), count: 10_000)
        rig.choose(1)
        rig.pass(20)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        let count = rig.sent.count
        rig.pass(20)
        XCTAssertTrue(Set(rig.codes).isSubset(of: [0, 1]))
        // The 0 stays wanted, but not forty times a second.
        XCTAssertEqual(Set(rig.codes[count...]), [0])
        XCTAssertLessThan(rig.sent.count, count + 82)
    }

    // MARK: The assist, the lock, the link and the background

    func testTheAssistStopsItAtOnce() {
        for count in 1...6 {
            var rig = Rig(353)
            rig.choose(0)
            rig.pass(until: count)
            rig.bike.assist = .on
            rig.pass(20)
            XCTAssertEqual(rig.sent.count, count)
            XCTAssertEqual(rig.status, .assist)
            XCTAssertFalse(rig.choose(0))
            // Arming has set Full. What the bike said before that is no reason to believe in a limit.
            rig.bike.assist = .off
            rig.pass(1)
            XCTAssertEqual(rig.status, .unconfirmed(4))
            rig.pass(8)
            XCTAssertEqual(rig.asked.count, 1)
            rig.report(350)
            XCTAssertEqual(rig.status, .on(4))
            XCTAssertEqual(rig.sent.count, count, "and nothing by itself")
        }
    }

    func testAfterAnAssistThatWasNeverArmedTheBikeSaysSo() {
        var rig = Rig(353)
        rig.bike.assist = .on
        rig.pass(3)
        rig.bike.assist = .off
        rig.pass(7)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        rig.report(353)
        XCTAssertEqual(rig.status, .on(1))
        // Full stays Full, so there is no doubt.
        rig = Rig()
        rig.bike.assist = .on
        rig.pass(3)
        rig.bike.assist = .off
        rig.pass(0.1)
        XCTAssertEqual(rig.status, .on(4))
    }

    func testALostAssistHasToBeStoppedFirst() {
        var rig = Rig(353)
        rig.bike.assist = .on
        rig.pass(1)
        rig.bike.assist = .lost
        rig.report(350)
        rig.pass(10)
        XCTAssertEqual(rig.status, .assistLost)
        XCTAssertFalse(rig.choose(1))
        XCTAssertEqual(rig.codes, [])
    }

    func testALockCodeStopsItAndTheZeroComesAfterIt() {
        for count in 3...5 {
            var rig = Rig()
            rig.choose(1)
            rig.pass(until: count)
            rig.bike.isLockRunning = true
            rig.pass(20)
            XCTAssertEqual(rig.sent.count, count)
            XCTAssertEqual(rig.status, .lock(4))
            XCTAssertFalse(rig.choose(1))
            rig.bike.isLockRunning = false
            rig.pass(5)
            XCTAssertEqual(rig.codes, Array(whole[1].prefix(count)) + [0])
            XCTAssertEqual(rig.status, .unconfirmed(4))
        }
    }

    func testInTheBackgroundOnlyTheZeroIsSent() {
        var rig = Rig()
        rig.choose(1)
        rig.pass(until: 3)
        rig.bike.isAway = true
        rig.pass(10)
        XCTAssertEqual(rig.codes, [0, 1, 6, 0])
        XCTAssertFalse(rig.choose(1))
        rig.bike.isAway = false
        rig.pass(5)
        XCTAssertEqual(rig.codes, [0, 1, 6, 0])
        XCTAssertEqual(rig.status, .unconfirmed(4))
    }

    func testTheLinkIsLostInTheMiddle() {
        for count in 1...6 {
            var rig = Rig()
            rig.choose(1)
            rig.pass(until: count)
            rig.bike.isReady = false
            rig.report(nil)
            rig.pass(5)
            XCTAssertEqual(rig.status, .unread)
            XCTAssertEqual(rig.sent.count, count)
            rig.bike.isReady = true
            rig.pass(3)
            XCTAssertEqual(rig.sent.count, count, "nothing before the bike has said which firmware it has")
            rig.report(350)
            rig.pass(2)
            XCTAssertEqual(rig.codes, Array(whole[1].prefix(count)) + (count > 2 ? [0] : []))
            XCTAssertEqual(rig.status, .unconfirmed(4), "that can be from before the knock")
            XCTAssertEqual(rig.asked.count, 0)
            rig.pass(3)
            XCTAssertEqual(rig.asked.count, 1)
            rig.report(350)
            XCTAssertEqual(rig.status, .on(4))
        }
    }

    func testAHigherStepWaitsAndTheLinkIsLost() {
        var rig = Rig(354)
        rig.choose(2)
        rig.pass(20)
        rig.bike.isReady = false
        rig.report(nil)
        rig.pass(30)
        rig.bike.isReady = true
        rig.pass(0.5)
        rig.report(354)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        rig.pass(4)
        rig.report(354)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        rig.pass(1.2)
        rig.report(352)
        XCTAssertEqual(rig.status, .on(2))
    }

    /// Nothing was under way, so what the bike says is true at once.
    func testAQuietLostLinkBringsNoDoubt() {
        for step in 0...4 {
            for hasChosen in [false, true] {
                var rig = Rig(hasChosen ? AmpLimit.version((step + 1) % 5) : AmpLimit.version(step))
                if hasChosen {
                    rig.choose(step)
                    rig.pass(4)
                    rig.report(AmpLimit.version(step))
                    rig.pass(2)
                }
                let asked = rig.asked.count
                rig.bike.isReady = false
                rig.report(nil)
                rig.pass(3)
                rig.bike.isReady = true
                rig.pass(1)
                rig.report(AmpLimit.version(step))
                XCTAssertEqual(rig.status, .on(step))
                rig.pass(20)
                XCTAssertEqual(rig.status, .on(step))
                XCTAssertEqual(rig.asked.count, asked)
            }
        }
    }

    // MARK: Full, and what may hide behind it

    /// The controller says Full also when it took the codes for the assist's and locked. The app cannot tell the two apart.
    func testEveryFallToFullIsFollowedByAZero() {
        // Nobody asked for it.
        var rig = Rig(354)
        rig.report(350)
        rig.pass(1)
        XCTAssertEqual(rig.codes, [0])
        // It was asked for.
        rig = Rig(354)
        rig.choose(4)
        rig.pass(4)
        rig.report(350)
        XCTAssertEqual(rig.status, .on(4))
        rig.pass(2)
        XCTAssertEqual(rig.codes, whole[4] + [0])
        // Back to the step in force, and then it falls.
        rig = Rig(354)
        rig.choose(2)
        rig.pass(4)
        rig.choose(0)
        rig.pass(4)
        rig.report(350)
        rig.pass(2)
        XCTAssertEqual(rig.codes, whole[2] + whole[0] + [0])
        // Full asked for at Full, because a lower one was never reported: no report can come, so the 0 comes at once.
        rig = Rig()
        rig.choose(1)
        rig.pass(4)
        rig.choose(4)
        rig.pass(5)
        XCTAssertEqual(rig.codes, whole[1] + whole[4] + [0])
        // Full asked for in doubt, at Full.
        rig = Rig(353)
        rig.bike.assist = .on
        rig.pass(0.1)
        rig.report(350)
        rig.pass(1)
        rig.bike.assist = .off
        rig.pass(0.1)
        rig.report(350)
        rig.choose(4)
        rig.pass(7)
        rig.report(350)
        rig.pass(1)
        XCTAssertEqual(rig.status, .on(4))
        XCTAssertEqual(rig.codes, whole[4] + [0])
        // It fell while the link was gone.
        rig = Rig(354)
        rig.bike.isReady = false
        rig.report(nil)
        rig.pass(1)
        rig.bike.isReady = true
        rig.report(350)
        rig.pass(1)
        XCTAssertEqual(rig.codes, [0])
        // The assist did it: STOP has sent its own.
        rig = Rig(354)
        rig.bike.assist = .on
        rig.pass(1)
        rig.report(350)
        rig.pass(1)
        rig.bike.assist = .off
        rig.pass(8)
        XCTAssertEqual(rig.codes, [])
    }

    // MARK: A higher step that is not reported

    func testWhileAHigherStepWaitsTheVersionIsReadNowAndThen() {
        var rig = Rig(354)
        rig.choose(2)
        rig.pass(until: 6)
        rig.pass(30)
        XCTAssertGreaterThanOrEqual(rig.asked.count, 4)
        XCTAssertLessThanOrEqual(rig.asked.count, 6)
        for (a, b) in zip(rig.asked, rig.asked.dropFirst()) { XCTAssertGreaterThan(b - a, 5) }
        rig.report(354)
        XCTAssertEqual(rig.status, .throttle(0, for: 2), "nothing new")
        // Not while nobody sees the page, and at once when it is there again.
        let count = rig.asked.count
        rig.bike.isAway = true
        rig.pass(60)
        XCTAssertEqual(rig.asked.count, count)
        rig.bike.isAway = false
        rig.pass(0.1)
        XCTAssertEqual(rig.asked.count, count + 1)
        rig.report(352)
        rig.pass(60)
        XCTAssertEqual(rig.status, .on(2))
        XCTAssertEqual(rig.asked.count, count + 1)
    }

    func testAHigherStepCanBeSentAgainAfterTenSeconds() {
        var rig = Rig(354)
        rig.choose(2)
        rig.pass(8)
        rig.choose(2)
        rig.pass(1)
        XCTAssertEqual(rig.codes, whole[2])
        rig.pass(6)
        XCTAssertNil(AmpLimit.state(rig.status).chosen, "so the slider tells the same step once more")
        rig.choose(2)
        XCTAssertEqual(rig.status, .sending(0, to: 2))
        rig.pass(5)
        XCTAssertEqual(rig.codes, whole[2] + whole[2])
        XCTAssertEqual(rig.status, .throttle(0, for: 2))
    }

    // MARK: Old reports around the assist

    /// The bike said 10 A shortly before ARM, and that arrives after STOP.
    func testAnOldReportAfterStopIsNotBelieved() {
        var rig = Rig()
        rig.choose(0)
        rig.pass(4)
        XCTAssertEqual(rig.status, .waiting(4, for: 0))
        rig.bike.assist = .on
        rig.pass(1)
        rig.bike.assist = .off
        rig.pass(0.5)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        rig.report(354)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        rig.pass(2)
        rig.report(350)
        XCTAssertEqual(rig.status, .unconfirmed(4), "nor is this one, before the app has asked itself")
        rig.pass(3.5)
        XCTAssertEqual(rig.asked.count, 1)
        rig.report(350)
        XCTAssertEqual(rig.status, .on(4))
    }

    func testAReportWhileTheAssistRunsEndsNoDoubt() {
        for version in [350, 353, 354] {
            for before in [350, 353] {
                var rig = Rig(before)
                rig.bike.assist = .on
                rig.pass(1)
                rig.report(version)
                XCTAssertEqual(rig.status, .assist)
                rig.pass(1)
                rig.bike.assist = .off
                rig.pass(0.1)
                XCTAssertEqual(rig.status, before == 350 && version == 350 ? .on(4) : .unconfirmed(4), "\(before) \(version)")
            }
        }
    }

    /// Two choices can be made in the time of doubt. The words are those of the choice, and never "On" or "Full".
    func testAChoiceInDoubt() {
        var rig = Rig(353)
        rig.bike.assist = .on
        rig.pass(1)
        rig.bike.assist = .off
        rig.pass(0.1)
        rig.choose(1)
        rig.pass(4)
        rig.report(353)
        XCTAssertEqual(rig.status, .waiting(4, for: 1), "it can be the one from before the assist")
        rig.pass(2)
        XCTAssertEqual(rig.asked.count, 1)
        rig.report(353)
        XCTAssertEqual(rig.status, .on(1))
        XCTAssertEqual(rig.codes, whole[1])
    }

    // MARK: When the app itself is slow

    /// The main thread hung, so nobody looked while the answer was missing.
    func testAnAnswerThatIsHeardLateCountsAsLate() {
        for (first, second) in [(0.65, 0.04), (0.35, 0.35)] {
            var knock = LimitKnock(), now = 10.0, codes: [Int] = []
            knock.link(.init(isReady: true), now: now)
            knock.heard(version: 350, now: now)
            _ = knock.choose(1, now: now)
            func send(_ after: Double) {
                for _ in 0..<100 {
                    now += 0.025
                    guard case let .send(code) = knock.tick(now) else { continue }
                    codes.append(code)
                    now += after
                    return knock.written(.confirmed, now: now)
                }
            }
            for after in [0.04, 0.04, first, second, 0.04] { send(after) }
            XCTAssertEqual(codes, first > 0.6 ? [0, 1, 6, 0, 1] : [0, 1, 6, 1, 0])
        }
    }

    func testAVersionThatIsLostCutsTheKnock() {
        var rig = Rig(353)
        rig.choose(0)
        rig.pass(until: 3)
        rig.report(346)
        rig.report(353)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        rig.pass(6)
        XCTAssertEqual(rig.codes, [0, 1, 7, 0])
        rig.report(353)
        XCTAssertEqual(rig.status, .on(1))
    }

    func testEveryCutHasThreeTriesForItsZero() {
        var rig = Rig()
        for _ in 0..<2 {
            let count = rig.sent.count
            rig.choose(1)
            rig.pass(until: count + 3)
            rig.bike.isAway = true
            rig.answers = Array(repeating: (.failed, 0.04), count: 3)
            rig.pass(10)
            XCTAssertEqual(rig.codes[count...], [0, 1, 6, 0, 0, 0])
            rig.bike.isAway = false
            rig.pass(0.1)
        }
        // Given up, and then there is a new reason for one.
        rig = Rig(354)
        rig.choose(1)
        rig.pass(until: 3)
        rig.bike.isAway = true
        rig.answers = Array(repeating: (.failed, 0.04), count: 3)
        rig.pass(10)
        XCTAssertEqual(rig.codes, [0, 1, 6, 0, 0, 0])
        rig.report(350)
        rig.pass(1)
        XCTAssertEqual(rig.codes, [0, 1, 6, 0, 0, 0, 0])
    }

    /// The riding page stays that long.
    func testItSaysHowLongItSends() {
        var rig = Rig()
        XCTAssertFalse(rig.knock.isSending(rig.now))
        rig.choose(1)
        rig.pass(2)
        XCTAssertTrue(rig.knock.isSending(rig.now))
        rig.pass(2)
        XCTAssertFalse(rig.knock.isSending(rig.now), "it only waits now")
        // Three tries that all wait for an answer take longer than the page may stay.
        rig = Rig()
        rig.answers = (0..<3).flatMap { _ in [(.confirmed, 0.04), (.confirmed, 0.04), (.noAnswer, 3)] }
        rig.choose(1)
        rig.pass(8.9)
        XCTAssertTrue(rig.knock.isSending(rig.now))
        rig.pass(0.2)
        XCTAssertFalse(rig.knock.isSending(rig.now))
        XCTAssertEqual(rig.status, .sending(4, to: 1), "it goes on without the page")
    }

    // MARK: In words

    func testWords() {
        let waits = "Waiting for a closed throttle and still pedals."
        func note(_ status: LimitKnock.Status) -> String { AmpLimit.state(status).note.replacingOccurrences(of: "\u{00A0}", with: " ") }
        XCTAssertEqual(note(.on(1)), "On. The bike says 15 A.")
        XCTAssertEqual(note(.on(4)), "Full. No limit is on.")
        XCTAssertEqual(note(.sending(4, to: 1)), "Sending.")
        XCTAssertEqual(note(.waiting(4, for: 1)), "Waiting for the bike.")
        XCTAssertEqual(note(.throttle(0, for: 1)), waits)
        XCTAssertEqual(note(.unconfirmed(4)), "Can't confirm. The bike may still be on Full.")
        XCTAssertEqual(note(.assist), "Off while the wheelie assist is on.")
        XCTAssertEqual(note(.unsupported), "Needs new bike firmware. No limit is on.")
        for grey in [LimitKnock.Status.unread, .unsupported, .assist, .assistLost, .lock(1)] {
            XCTAssertFalse(AmpLimit.state(grey).isOn)
            XCTAssertNil(AmpLimit.state(grey).wanted)
        }
        XCTAssertEqual(AmpLimit.state(.throttle(0, for: 1)), .init(isOn: true, step: 0, wanted: 1, note: waits, isSure: false))
        for step in 0...4 {
            for status in [LimitKnock.Status.sending(4, to: step), .waiting(4, for: step), .throttle(0, for: step), .unconfirmed(step), .unread] {
                XCTAssertFalse(AmpLimit.state(status).note.hasPrefix("On"), "only when the bike has said so")
            }
        }
    }

    func testTheRiderReadsOneFirmware() {
        XCTAssertEqual((350...354).map(AmpLimit.firmware), [350, 350, 350, 350, 350])
        XCTAssertEqual([341, 345, 346, 355].map(AmpLimit.firmware), [341, 345, 346, 355])
    }
}
