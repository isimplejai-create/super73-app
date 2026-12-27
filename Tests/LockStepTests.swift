import XCTest

/// The level control's rules stay true while a lock or cap code is sent, and after it.
final class LockStepTests: XCTestCase {
    /// Sends levels half a second apart, each confirmed after 0.1 s, and returns the time after the last one.
    private func send(_ levels: [Int], from start: Int, _ stepper: inout AssistStepper, at t: Double) -> Double {
        var now = t, at = start
        for level in levels {
            XCTAssertTrue(stepper.open(level: level, from: at, now: now), "\(at) to \(level)")
            XCTAssertTrue(stepper.writing)
            // Nobody else can send now.
            XCTAssertEqual(stepper.step(from: at, up: false, now: now + 0.05), .ignore)
            XCTAssertFalse(stepper.open(level: level, from: at, now: now + 0.05))
            stepper.note(level: level, now: now + 0.1)
            stepper.finished(now: now + 0.1)
            XCTAssertFalse(stepper.writing)
            at = level
            now += 0.5
        }
        return now
    }

    func testTheWholeLockCodePasses() {
        var stepper = AssistStepper()
        stepper.note(level: 0, now: 0)
        _ = send([1, 2, 3, 4, 3, 2, 1, 0], from: 0, &stepper, at: 0)
    }

    func testAfterItPlus4StillNeedsFiveSecondsFromZero() {
        var stepper = AssistStepper()
        stepper.note(level: 0, now: 0)
        let t = send([1, 2, 3, 4, 3], from: 0, &stepper, at: 0)   // left 0 at 0.1
        guard case .refuse = stepper.step(from: 3, up: true, now: t) else { return XCTFail("+4 so soon after 0") }
        guard case .refuse = stepper.step(from: 3, up: true, now: 5.05) else { return XCTFail("+4 so soon after 0") }
        XCTAssertEqual(stepper.step(from: 3, up: true, now: 5.2), .send(4))
    }

    func testTheGapHoldsForBoth() {
        var stepper = AssistStepper()
        stepper.note(level: 2, now: 0)
        XCTAssertTrue(stepper.open(level: 3, from: 2, now: 10))
        stepper.finished(now: 10.1)
        XCTAssertFalse(stepper.open(level: 4, from: 3, now: 10.2))
        XCTAssertEqual(stepper.step(from: 3, up: false, now: 10.2), .ignore)
        XCTAssertTrue(stepper.open(level: 4, from: 3, now: 10.31))
        XCTAssertGreaterThanOrEqual(LockCode.gap, AssistStepper.minGap)
        XCTAssertGreaterThanOrEqual(LockCode.clearOfZero, AssistStepper.lockGuard)
    }

    func testOnlyOneStepAndOnlyRealLevels() {
        for from in -1...6 {
            for level in -1...6 {
                var stepper = AssistStepper()
                let isStep = abs(level - from) == 1 && (0...4).contains(level) && (0...4).contains(from)
                XCTAssertEqual(stepper.open(level: level, from: from, now: 10), isStep, "\(from) to \(level)")
                XCTAssertEqual(stepper.writing, isStep, "\(from) to \(level)")
            }
        }
    }
}
