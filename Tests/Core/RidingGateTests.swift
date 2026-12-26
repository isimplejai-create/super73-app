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
}
