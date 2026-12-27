import XCTest

/// How often the hand is ticked, what a reading is worth after its connection, and when the connection is not to be cut.
final class SmallRuleTests: XCTestCase {
    // MARK: Ticks

    /// The times of the ticks while spokes go by at these times. The drawing asks once a frame, first for what is owed and
    /// then for each spoke, as the app does.
    private func ticks(_ spokes: [Double], hertz: Double = 120, until end: Double) -> [Double] {
        var pace = TickPace(), out: [Double] = [], left = spokes[...]
        for i in 0...Int(end * hertz) {
            let now = Double(i) / hertz
            if pace.isDue(at: now) { out.append(now) }
            while let next = left.first, next <= now {
                left.removeFirst()
                if pace.heard(at: now) { out.append(now) }
            }
        }
        return out
    }

    func testAFastWheelTicksEvenlyAboutThirtyTimesASecond() {
        for hertz in [120.0, 60, 30] {
            for spokesPerSecond in [35.0, 60, 100, 200] {
                let t = ticks((0..<Int(3 * spokesPerSecond)).map { Double($0) / spokesPerSecond }, hertz: hertz, until: 3)
                let what = "\(spokesPerSecond) spokes a second at \(hertz) frames"
                XCTAssertEqual(Double(t.count) / 3, 30, accuracy: 3.5, what)
                for (a, b) in zip(t, t.dropFirst()) {
                    XCTAssertGreaterThan(b - a, 0.029, what)
                    XCTAssertLessThan(b - a, 0.068, what)
                }
            }
        }
    }

    func testASlowWheelTicksOncePerSpoke() {
        let spokes = [0.0, 0.05, 0.12, 0.2, 0.35, 0.6, 1.0, 1.7]
        let t = ticks(spokes, until: 2.5)
        XCTAssertEqual(t.count, spokes.count)
        for (tick, spoke) in zip(t, spokes) { XCTAssertEqual(tick, spoke, accuracy: 0.009, "and at once") }
    }

    /// A real flick, from 11 turns a second down to standing.
    func testTheEndOfAFlickLosesNoSpoke() {
        var spokes: [Double] = [], angle = 0.0, speed = 70.0, passed = 0
        let dt = 1.0 / 120
        var t = 0.0
        while speed > 0.05 {
            speed *= exp(-dt * 0.42)
            angle += speed * dt
            t += dt
            while Int(angle / (2 * .pi / 18)) > passed { passed += 1; spokes.append(t) }
        }
        let out = ticks(spokes, until: t + 1)
        // Below 25 spokes a second each has its own tick.
        let slow = spokes.indices.dropFirst().filter { spokes[$0] - spokes[$0 - 1] > 0.04 }.map { spokes[$0] }
        XCTAssertGreaterThan(slow.count, 30)
        for s in slow { XCTAssertTrue(out.contains { $0 >= s - 1e-9 && $0 - s < 0.02 }, "\(s)") }
        XCTAssertLessThan(Double(out.count), t * 31)
        XCTAssertGreaterThan(spokes.count, 2 * out.count - slow.count, "the fast part really was thinned out")
    }

    func testWhatIsOwedIsNotPaidLate() {
        var pace = TickPace()
        XCTAssertTrue(pace.heard(at: 1))
        XCTAssertFalse(pace.heard(at: 1.01))
        XCTAssertFalse(pace.isDue(at: 1.02))
        XCTAssertFalse(pace.isDue(at: 5), "the drawing was covered in between")
        XCTAssertFalse(pace.isDue(at: 5.1))
        XCTAssertTrue(pace.heard(at: 5.2))
    }

    // MARK: What outlasts its connection

    func testAReadingSaysWhenItsConnectionIsOver() {
        var k = Kept<Int>()
        XCTAssertNil(k.value)
        XCTAssertFalse(k.isOld)
        k.linkEnded()
        XCTAssertFalse(k.isOld, "there is nothing that could be old")
        k.heard(663)
        XCTAssertEqual(k.live, 663)
        XCTAssertFalse(k.isOld)
        k.linkEnded()
        XCTAssertEqual(k.value, 663)
        XCTAssertNil(k.live)
        XCTAssertTrue(k.isOld, "also while the next connection has not said it again")
        k.heard(663)
        XCTAssertFalse(k.isOld)
        XCTAssertEqual(k.live, 663)
    }

    // MARK: When the connection stays

    func testNothingCutsTheConnectionInTheMiddleOfARun() {
        XCTAssertNil(LinkHold.reason(isAssistActive: false, isSendingCode: false))
        XCTAssertEqual(LinkHold.reason(isAssistActive: true, isSendingCode: false), "Not while the wheelie assist is active.")
        XCTAssertEqual(LinkHold.reason(isAssistActive: false, isSendingCode: true), "Not while a lock code is being sent.")
        XCTAssertEqual(LinkHold.reason(isAssistActive: true, isSendingCode: true), "Not while the wheelie assist is active.")
    }
}
