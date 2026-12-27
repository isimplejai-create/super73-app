import XCTest

/// How long the end of a code stays on its page, and which page may close it.
final class LockVisitTests: XCTestCase {
    private func report(_ stop: LockCode.Stop?) -> LockCode.Report {
        LockCode.Report(goal: .unlock, stop: stop, levels: [3], codes: [], mayBeCapped: false, isAtZero: stop == nil, lastLevel: stop == nil ? 0 : 3, isUntouched: false)
    }

    func testAWarningOutlastsALinkThatComesBack() {
        var v = LockVisit()
        v.link(isReady: true)
        v.open(1)
        v.ended(report(.block(.notConnected)))
        for ready in [false, true, false, true] {
            v.link(isReady: ready)
            XCTAssertNotNil(v.report)
        }
        v.started()
        XCTAssertNil(v.report)
    }

    func testWhatWasSentIsForgottenWithTheConnection() {
        var v = LockVisit()
        v.link(isReady: true)
        v.ended(report(nil))
        v.link(isReady: true)
        XCTAssertNotNil(v.report)
        v.link(isReady: false)
        XCTAssertNil(v.report)
    }

    func testLeavingThePagePutsItAway() {
        var v = LockVisit()
        v.open(1)
        v.ended(report(.cancelled))
        XCTAssertTrue(v.leave(1, isRunning: false))
        XCTAssertNil(v.report)
    }

    /// Back in the middle of a code: how it ended is told on the next visit, and put away after that.
    func testAnEndAfterThePageWasLeftWaits() {
        var v = LockVisit()
        v.open(1)
        XCTAssertTrue(v.leave(1, isRunning: true))
        v.ended(report(.cancelled))
        v.open(2)
        XCTAssertNotNil(v.report)
        XCTAssertTrue(v.leave(2, isRunning: false))
        XCTAssertNil(v.report)
    }

    /// SwiftUI can say that the old page is gone after the new one is there.
    func testALateGoodbyeOfTheOldPageDoesNotCloseTheNewOne() {
        var v = LockVisit()
        v.open(1)
        XCTAssertTrue(v.leave(1, isRunning: false))
        v.open(2)
        XCTAssertFalse(v.leave(1, isRunning: true))
        XCTAssertTrue(v.isOpen)
        XCTAssertTrue(v.leave(2, isRunning: true))
        XCTAssertFalse(v.isOpen)
        XCTAssertFalse(v.leave(2, isRunning: true), "once")
    }

    /// Another connection gives the level control back.
    func testTheLevelControlIsBackAfterAnotherConnection() {
        func saysOff(_ v: LockVisit) -> Bool { v.report!.lines.contains { $0.contains("level control stays off") } }
        var v = LockVisit()
        v.link(isReady: true)
        v.ended(report(.noAnswer(3)))
        v.link(isReady: true)
        XCTAssertTrue(saysOff(v))
        v.link(isReady: false)
        XCTAssertFalse(saysOff(v))
        v.link(isReady: true)
        XCTAssertFalse(saysOff(v))
        XCTAssertTrue(v.report!.lines.contains { $0.contains("may not be at level 0") }, "the warning itself stays")
        // The next one says it again.
        v.ended(report(.noAnswer(3)))
        XCTAssertTrue(saysOff(v))
    }

    func testALateAnswerReachesTheReport() {
        var v = LockVisit()
        v.ended(report(.noAnswer(2)))
        v.heardLate(true)
        XCTAssertEqual(v.report?.isAnsweredLate, true)
    }
}
