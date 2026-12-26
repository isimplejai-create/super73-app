import XCTest

final class SlideRuleTests: XCTestCase {
    private func dragged(from level: Int, to position: Double) -> SlideRule {
        var rule = SlideRule()
        rule.begin(level: level)
        rule.drag(to: position)
        return rule
    }

    /// Time passes the way the screen delivers it, one frame after another.
    private func wait(_ rule: inout SlideRule, _ seconds: Double) {
        let frames = Int((seconds * 100).rounded())
        for _ in 0..<frames { rule.tick(0.01) }
    }

    private func end(from level: Int, to position: Double) -> SlideEnd {
        var rule = dragged(from: level, to: position)
        return rule.end(level: level)
    }

    func testJawsStayWithinOneLevelAndOnTheScale() {
        XCTAssertNil(SlideRule().jaws)
        XCTAssertEqual(dragged(from: 2, to: 2.4).jaws, 2.4)
        XCTAssertEqual(dragged(from: 2, to: 9).jaws, 3)
        XCTAssertEqual(dragged(from: 2, to: -9).jaws, 1)
        XCTAssertEqual(dragged(from: 0, to: -9).jaws, 0)
        XCTAssertEqual(dragged(from: 4, to: 9).jaws, 4)
        var rule = SlideRule()
        rule.begin(level: 2)
        XCTAssertEqual(rule.jaws, 2)
    }

    func testEndingMoreThanHalfALevelAwayStepsOnce() {
        XCTAssertEqual(end(from: 2, to: 2), .none)
        XCTAssertEqual(end(from: 2, to: 2.5), .none)
        XCTAssertEqual(end(from: 2, to: 1.5), .none)
        XCTAssertEqual(end(from: 2, to: 2.51), .up)
        XCTAssertEqual(end(from: 2, to: 1.49), .down)
        XCTAssertEqual(end(from: 4, to: 3), .down)
        XCTAssertEqual(end(from: 0, to: -1), .none)
    }

    func testPlusFourNeedsTheWholeHold() {
        var short = dragged(from: 3, to: 4)
        wait(&short, 0.69)
        XCTAssertEqual(short.holdProgress, 0.69 / 0.7, accuracy: 1e-9)
        XCTAssertEqual(short.end(level: 3), .needsHold)

        var full = dragged(from: 3, to: 4)
        wait(&full, 0.35)
        XCTAssertEqual(full.holdProgress, 0.5, accuracy: 1e-9)
        wait(&full, 0.4)
        XCTAssertEqual(full.holdProgress, 1)
        XCTAssertEqual(full.end(level: 3), .up)
    }

    func testHoldCountsOnlyPastThreeAndAHalfAndFallsBackFiveTimesFaster() {
        var rule = dragged(from: 3, to: 3.5)
        wait(&rule, 1)
        XCTAssertEqual(rule.holdProgress, 0)
        rule.drag(to: 3.6)
        wait(&rule, 0.56)
        XCTAssertEqual(rule.holdProgress, 0.8, accuracy: 1e-9)
        rule.drag(to: 3.4)
        wait(&rule, 0.07)
        XCTAssertEqual(rule.holdProgress, 0.3, accuracy: 1e-9)
        wait(&rule, 1)
        XCTAssertEqual(rule.holdProgress, 0)
    }

    func testOnlyTheStepIntoFourAsksForAHold() {
        var down = dragged(from: 4, to: 4)
        wait(&down, 1)
        XCTAssertEqual(down.holdProgress, 0)
        XCTAssertEqual(end(from: 2, to: 3), .up)
    }

    func testCancelAndEndClearEverything() {
        var rule = dragged(from: 3, to: 4)
        wait(&rule, 1)
        rule.cancel()
        XCTAssertNil(rule.jaws)
        XCTAssertEqual(rule.holdProgress, 0)
        XCTAssertEqual(rule.end(level: 3), .none)

        rule.drag(to: 4)  // no drag without a begin
        wait(&rule, 1)
        XCTAssertNil(rule.jaws)
        XCTAssertEqual(rule.holdProgress, 0)

        rule.begin(level: 3)
        rule.drag(to: 4)
        wait(&rule, 1)
        XCTAssertEqual(rule.end(level: 3), .up)
        XCTAssertNil(rule.jaws)
        XCTAssertEqual(rule.holdProgress, 0)
    }

    func testANewSlideStartsItsHoldFromNothing() {
        var rule = dragged(from: 3, to: 4)
        wait(&rule, 1)
        rule.begin(level: 3)
        XCTAssertEqual(rule.holdProgress, 0)
    }

    func testALevelThatChangedDuringTheSlideSendsNothing() {
        var up = dragged(from: 2, to: 3)
        XCTAssertEqual(up.end(level: 3), .none)  // a step from 3 would be +4 with no hold
        XCTAssertNil(up.jaws)

        var down = dragged(from: 3, to: 2)
        XCTAssertEqual(down.end(level: 2), .none)

        var same = dragged(from: 2, to: 3)
        XCTAssertEqual(same.end(level: 2), .up)
    }

    func testSyncCancelsTheSlideAtOnceWhenTheLevelDiffers() {
        for (began, now) in [(2, 3), (3, 2)] {
            var rule = dragged(from: began, to: 4)
            wait(&rule, 0.3)
            rule.sync(level: now)
            XCTAssertNil(rule.jaws)
            XCTAssertEqual(rule.holdProgress, 0)
            rule.drag(to: 4)
            XCTAssertNil(rule.jaws)
            XCTAssertEqual(rule.end(level: began), .none)
        }

        var same = dragged(from: 3, to: 4)
        wait(&same, 0.35)
        same.sync(level: 3)
        XCTAssertEqual(same.jaws, 4)
        XCTAssertEqual(same.holdProgress, 0.5, accuracy: 1e-9)
    }

    func testOnlyRealTimeFillsOrDrainsTheHold() {
        for position in [4.0, 3.0] {  // filling and draining
            var rule = dragged(from: 3, to: 4)
            wait(&rule, 0.35)
            rule.drag(to: position)
            for dt in [-1, 0, -Double.infinity, .infinity, .nan] {
                rule.tick(dt)
                XCTAssertEqual(rule.holdProgress, 0.5, accuracy: 1e-9, "dt \(dt) at \(position)")
            }
        }
    }

    func testOneLongFrameCountsAsATenthOfASecond() {
        var rule = dragged(from: 3, to: 4)
        rule.tick(1000)
        XCTAssertEqual(rule.holdProgress, 1.0 / 7.0, accuracy: 1e-9)
        XCTAssertEqual(rule.end(level: 3), .needsHold)
    }
}
