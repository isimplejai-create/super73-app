import XCTest

final class SlideRuleTests: XCTestCase {
    private func dragged(from level: Int, to position: Double) -> SlideRule {
        var rule = SlideRule()
        rule.begin(level: level)
        rule.drag(to: position)
        return rule
    }

    private func end(from level: Int, to position: Double) -> SlideEnd {
        var rule = dragged(from: level, to: position)
        return rule.end()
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
        short.tick(0.69)
        XCTAssertEqual(short.holdProgress, 0.69 / 0.7, accuracy: 1e-9)
        XCTAssertEqual(short.end(), .needsHold)

        var full = dragged(from: 3, to: 4)
        full.tick(0.35)
        XCTAssertEqual(full.holdProgress, 0.5, accuracy: 1e-9)
        full.tick(0.4)
        XCTAssertEqual(full.holdProgress, 1)
        XCTAssertEqual(full.end(), .up)
    }

    func testHoldCountsOnlyPastThreeAndAHalfAndFallsBackFiveTimesFaster() {
        var rule = dragged(from: 3, to: 3.5)
        rule.tick(1)
        XCTAssertEqual(rule.holdProgress, 0)
        rule.drag(to: 3.6)
        rule.tick(0.56)
        XCTAssertEqual(rule.holdProgress, 0.8, accuracy: 1e-9)
        rule.drag(to: 3.4)
        rule.tick(0.07)
        XCTAssertEqual(rule.holdProgress, 0.3, accuracy: 1e-9)
        rule.tick(1)
        XCTAssertEqual(rule.holdProgress, 0)
    }

    func testOnlyTheStepIntoFourAsksForAHold() {
        var down = dragged(from: 4, to: 4)
        down.tick(1)
        XCTAssertEqual(down.holdProgress, 0)
        XCTAssertEqual(end(from: 2, to: 3), .up)
    }

    func testCancelAndEndClearEverything() {
        var rule = dragged(from: 3, to: 4)
        rule.tick(1)
        rule.cancel()
        XCTAssertNil(rule.jaws)
        XCTAssertEqual(rule.holdProgress, 0)
        XCTAssertEqual(rule.end(), .none)

        rule.drag(to: 4)  // no drag without a begin
        rule.tick(1)
        XCTAssertNil(rule.jaws)
        XCTAssertEqual(rule.holdProgress, 0)

        rule.begin(level: 3)
        rule.drag(to: 4)
        rule.tick(1)
        XCTAssertEqual(rule.end(), .up)
        XCTAssertNil(rule.jaws)
        XCTAssertEqual(rule.holdProgress, 0)
    }

    func testANewSlideStartsItsHoldFromNothing() {
        var rule = dragged(from: 3, to: 4)
        rule.tick(1)
        rule.begin(level: 3)
        XCTAssertEqual(rule.holdProgress, 0)
    }
}
