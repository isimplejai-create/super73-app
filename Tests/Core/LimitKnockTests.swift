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

    private let whole = [[1, 7, 1, 11, 1], [1, 6, 1, 10, 1], [1, 5, 1, 9, 1], [1, 4, 1, 8, 1], [1, 3, 1, 7, 1]]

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
        rig.pass(until: 5)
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
        rig.pass(until: 5)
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
        XCTAssertEqual(rig.codes.count, 5)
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

    // MARK: A new choice

    func testTheNewestWins() {
        for count in 1...4 {
            var rig = Rig()
            rig.choose(0)
            rig.pass(until: count)
            rig.choose(3)
            rig.choose(2)
            rig.pass(6)
            XCTAssertEqual(Array(rig.codes.suffix(5)), whole[2], "\(count)")
            XCTAssertEqual(rig.codes.count, count + 5)
            // The controller has forgotten what there was of the first one: more than 1.2 s at 1.
            let start = rig.sent[count]
            XCTAssertEqual(start.code, 1)
            if count > 1 { XCTAssertGreaterThanOrEqual(rig.sent[count + 1].t - start.t, 1.5) }
        }
    }

    func testBackToWhatIsThereInTheMiddleSendsOnlyTheOne() {
        var rig = Rig()
        rig.choose(0)
        rig.pass(until: 2)
        rig.choose(4)
        XCTAssertEqual(rig.status, .on(4))
        rig.pass(5)
        XCTAssertEqual(rig.codes, [1, 7, 1])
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

    func testARefusedWriteStartsOverAfterOneAndAHalfSeconds() {
        for bad in 1...4 {
            var rig = Rig()
            rig.answers = Array(repeating: (.confirmed, 0.04), count: bad) + [(.failed, 0.04)]
            rig.choose(1)
            rig.pass(8)
            XCTAssertEqual(rig.codes, Array(whole[1].prefix(bad + 1)) + whole[1], "\(bad)")
            XCTAssertGreaterThanOrEqual(rig.sent[bad + 2].t - rig.sent[bad + 1].t, 1.5)
            XCTAssertEqual(rig.status, .waiting(4, for: 1))
        }
    }

    func testAnAnswerThatTakesTooLongStartsOver() {
        var rig = Rig()
        rig.answers = [(.confirmed, 0.04), (.confirmed, 0.65)]
        rig.choose(1)
        rig.pass(8)
        XCTAssertEqual(rig.codes, [1, 6] + whole[1])
        // Each in time, but the two together are too long for the controller.
        rig = Rig()
        rig.answers = [(.confirmed, 0.04), (.confirmed, 0.4), (.confirmed, 0.4)]
        rig.choose(1)
        rig.pass(8)
        XCTAssertEqual(rig.codes, [1, 6, 1] + whole[1])
    }

    func testThreeTriesAndNoMore() {
        for answer in [LimitKnock.Answer.failed, .noAnswer] {
            var rig = Rig()
            rig.answers = (0..<3).flatMap { _ in [(.confirmed, 0.04), (answer, answer == .failed ? 0.05 : 3.0)] }
            rig.choose(1)
            rig.pass(30)
            XCTAssertEqual(rig.codes, [1, 6, 1, 6, 1, 6, 1], "the last 1 takes the bike's byte back")
            XCTAssertEqual(rig.status, .unconfirmed(4))
        }
    }

    func testABusyLinkIsAskedAgainAndNotForEver() {
        var rig = Rig()
        rig.answers = Array(repeating: (.notSent, 0.02), count: 3)
        rig.choose(1)
        rig.pass(4)
        XCTAssertEqual(rig.codes, [1, 1, 1] + whole[1], "nothing was written, so the same one again")
        rig = Rig()
        rig.answers = Array(repeating: (.notSent, 0.0), count: 10_000)
        rig.choose(1)
        rig.pass(20)
        XCTAssertEqual(rig.status, .unconfirmed(4))
        let count = rig.sent.count
        rig.pass(20)
        XCTAssertEqual(rig.sent.count, count)
        XCTAssertEqual(Set(rig.codes), [1])
    }

    // MARK: The assist, the lock, the link and the background

    func testTheAssistStopsItAtOnce() {
        for count in 1...5 {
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

    func testALockCodeStopsItAndTheOneComesAfterIt() {
        for count in 2...4 {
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
            XCTAssertEqual(rig.codes, Array(whole[1].prefix(count)) + (count == 3 ? [] : [1]))
            XCTAssertEqual(rig.status, .unconfirmed(4))
        }
    }

    func testInTheBackgroundOnlyTheOneIsSent() {
        var rig = Rig()
        rig.choose(1)
        rig.pass(until: 2)
        rig.bike.isAway = true
        rig.pass(10)
        XCTAssertEqual(rig.codes, [1, 6, 1])
        XCTAssertFalse(rig.choose(1))
        rig.bike.isAway = false
        rig.pass(5)
        XCTAssertEqual(rig.codes, [1, 6, 1])
        XCTAssertEqual(rig.status, .unconfirmed(4))
    }

    func testTheLinkIsLostInTheMiddle() {
        for count in 1...5 {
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
            rig.pass(3)
            XCTAssertEqual(rig.codes, Array(whole[1].prefix(count)) + (count == 2 || count == 4 ? [1] : []))
            XCTAssertEqual(rig.status, .on(4))
        }
    }

    // MARK: In words

    func testWords() {
        func note(_ status: LimitKnock.Status) -> String { AmpLimit.state(status).note.replacingOccurrences(of: "\u{00A0}", with: " ") }
        XCTAssertEqual(note(.on(1)), "On. The bike says 15 A.")
        XCTAssertEqual(note(.on(4)), "Full. No limit is on.")
        XCTAssertEqual(note(.sending(4, to: 1)), "Sending.")
        XCTAssertEqual(note(.waiting(4, for: 1)), "Waiting for the bike.")
        XCTAssertEqual(note(.throttle(0, for: 1)), "Let go of the throttle to raise it.")
        XCTAssertEqual(note(.unconfirmed(4)), "Can't confirm. The bike may still be on Full.")
        XCTAssertEqual(note(.assist), "Off while the wheelie assist is on.")
        XCTAssertEqual(note(.unsupported), "Needs new bike firmware. No limit is on.")
        for grey in [LimitKnock.Status.unread, .unsupported, .assist, .assistLost, .lock(1)] {
            XCTAssertFalse(AmpLimit.state(grey).isOn)
            XCTAssertNil(AmpLimit.state(grey).wanted)
        }
        XCTAssertEqual(AmpLimit.state(.throttle(0, for: 1)), .init(isOn: true, step: 0, wanted: 1, note: "Let go of the throttle to raise it."))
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
