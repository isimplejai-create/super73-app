import XCTest

final class RidingGateTests: XCTestCase {
    private var gate = RidingGate()

    private func feed(_ mph: Double?, _ now: Double, blocked: Bool = false) -> Bool {
        gate.update(mph: mph, now: now, blocked: blocked)
        return gate.isRiding
    }

    func testOverThreeMphIsRidingAtOnce() {
        XCTAssertFalse(gate.isRiding)
        XCTAssertFalse(feed(3.0, 0))
        XCTAssertFalse(feed(2.9, 1))
        XCTAssertTrue(feed(3.1, 2))
    }

    func testGoesOffAfterThreeSlowSecondsInARow() {
        XCTAssertTrue(feed(10, 0))
        XCTAssertTrue(feed(3.0, 100))  // the three seconds start here, not at the last fast reading
        XCTAssertTrue(feed(0, 102.9))
        XCTAssertFalse(feed(2, 103))
    }

    func testOneFastReadingStartsTheCountAgain() {
        XCTAssertTrue(feed(10, 0))
        XCTAssertTrue(feed(2, 1))
        XCTAssertTrue(feed(3.1, 3))
        XCTAssertTrue(feed(2, 5))
        XCTAssertTrue(feed(2, 7.5))
        XCTAssertFalse(feed(2, 8))
    }

    func testFlickeringAroundThreeDoesNotFlap() {
        XCTAssertTrue(feed(3.1, 0))
        for i in 1...40 { XCTAssertTrue(feed(i % 2 == 0 ? 3.1 : 2.9, Double(i))) }
    }

    func testNoReadingKeepsTheState() {
        XCTAssertFalse(feed(nil, 0))
        XCTAssertTrue(feed(10, 1))
        XCTAssertTrue(feed(nil, 6))
        XCTAssertTrue(feed(nil, 60))
    }

    func testSilenceBetweenSlowReadingsIsNotInARow() {
        XCTAssertTrue(feed(10, 0))
        XCTAssertTrue(feed(2, 1))
        XCTAssertTrue(feed(nil, 2))
        XCTAssertTrue(feed(2, 10))  // the count starts again here
        XCTAssertTrue(feed(2, 12.9))
        XCTAssertFalse(feed(2, 13))
    }

    func testBlockedIsOffAtOnceAndForgetsTheCount() {
        XCTAssertTrue(feed(10, 0))
        XCTAssertTrue(feed(1, 1))
        XCTAssertFalse(feed(10, 2, blocked: true))
        XCTAssertFalse(feed(nil, 3))
        XCTAssertTrue(feed(10, 4))
        XCTAssertTrue(feed(1, 5))  // not counted from the slow reading at 1 s
    }

    func testAClockThatJumpsBackStartsTheCountAgain() {
        XCTAssertTrue(feed(10, 1000))
        XCTAssertTrue(feed(1, 1001))
        XCTAssertTrue(feed(1, 5))
        XCTAssertTrue(feed(1, 7))
        XCTAssertFalse(feed(1, 8))
    }

    // MARK: Left by hand

    func testLeftItStaysAwayUntilThreeSlowSeconds() {
        XCTAssertTrue(feed(20, 0))
        gate.leave()
        XCTAssertFalse(gate.isRiding)
        for t in 1...300 { XCTAssertFalse(feed(20, Double(t)), "a wrong speed that stays must not bring it back") }
        XCTAssertFalse(feed(3, 301))
        XCTAssertFalse(feed(2, 303.9))
        XCTAssertFalse(feed(3.1, 303.95), "not three seconds in a row")
        XCTAssertFalse(feed(0, 304))
        XCTAssertFalse(feed(0, 307))
        XCTAssertTrue(feed(3.1, 308), "a new ride")
    }

    func testSilenceDoesNotEndTheWait() {
        XCTAssertTrue(feed(20, 0))
        gate.leave()
        XCTAssertFalse(feed(1, 1))
        for t in 2...60 { XCTAssertFalse(feed(nil, Double(t))) }
        XCTAssertFalse(feed(1, 61))
        XCTAssertFalse(feed(20, 62))
        XCTAssertFalse(feed(20, 63))
    }

    /// The wheelie screen has its own word, whatever was left before.
    func testLeavingChangesNothingForTheWheelieScreen() {
        XCTAssertTrue(feed(20, 0))
        gate.leave()
        for t in 1...3 { XCTAssertFalse(feed(20, Double(t), blocked: true)) }
        XCTAssertFalse(feed(20, 4), "closing the wheelie screen does not bring it back either")
        // Three slow seconds are that also behind the wheelie screen.
        for t in 5...8 { XCTAssertFalse(feed(0, Double(t), blocked: true)) }
        XCTAssertFalse(feed(20, 9, blocked: true))
        XCTAssertTrue(feed(20, 10))
    }

    func testThereIsNothingToLeaveWhenItDoesNotShow() {
        gate.leave()
        XCTAssertTrue(feed(20, 0))
    }
}
