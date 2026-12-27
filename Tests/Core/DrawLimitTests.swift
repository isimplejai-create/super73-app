import XCTest

/// What the drawing gives up when the phone is warm or saves power, when it takes it back, and that it never sleeps through
/// something that moves it.
final class DrawLimitTests: XCTestCase {
    // MARK: What is given up

    func testEachStateHasItsLimit() {
        let normal = DrawLimit()
        XCTAssertEqual(normal, DrawLimit(heat: .nominal, isLowPower: false))
        XCTAssertEqual(normal.rate, 120)
        XCTAssertTrue(normal.tilts && normal.flows && normal.rolls)
        for limit in [DrawLimit(heat: .fair, isLowPower: false), DrawLimit(heat: .nominal, isLowPower: true),
                      DrawLimit(heat: .fair, isLowPower: true)] {
            XCTAssertEqual(limit.rate, 60)
            XCTAssertTrue(limit.tilts && limit.flows && limit.rolls)
        }
        for low in [false, true] {
            let hot = DrawLimit(heat: .serious, isLowPower: low)
            XCTAssertEqual(hot.rate, 30)
            XCTAssertFalse(hot.tilts)
            XCTAssertTrue(hot.flows)
            let worst = DrawLimit(heat: .critical, isLowPower: low)
            XCTAssertLessThan(worst.rate, 30)
            XCTAssertFalse(worst.tilts || worst.flows || worst.rolls)
        }
    }

    func testAHotterPhoneNeverDrawsMore() {
        for low in [false, true] {
            let all = PhoneHeat.allCases.map { DrawLimit(heat: $0, isLowPower: low) }
            for (a, b) in zip(all, all.dropFirst()) {
                XCTAssertLessThanOrEqual(b.rate, a.rate)
                XCTAssertGreaterThanOrEqual(b.rulerStep, a.rulerStep)
                XCTAssertGreaterThanOrEqual(b.chartStep, a.chartStep)
            }
        }
    }

    func testTheChartStillShowsEveryReadingInTime() {
        for heat in PhoneHeat.allCases {
            // Readings come every 1.2 s.
            XCTAssertLessThanOrEqual(DrawLimit(heat: heat, isLowPower: true).chartStep, 1)
        }
    }

    func testEvenTheLowestRateKeepsItsTime() {
        // The engine counts a frame as 0.05 s at most. Slower than that, a flight would take longer than it may.
        XCTAssertGreaterThanOrEqual(DrawLimit(heat: .critical, isLowPower: true).rate, 20)
    }

    func testTheDisplayLinkKeepsToTheLimit() {
        for heat in PhoneHeat.allCases {
            let limit = DrawLimit(heat: heat, isLowPower: false)
            for pace in [FramePace.full, .slow] {
                let rates = pace.rates(limit, isTouched: false)!
                XCTAssertLessThanOrEqual(Double(rates.highest), limit.rate)
                XCTAssertLessThanOrEqual(rates.lowest, rates.highest)
                XCTAssertGreaterThan(rates.lowest, 0)
            }
            XCTAssertEqual(Double(FramePace.full.rates(limit, isTouched: false)!.highest), limit.rate)
            XCTAssertGreaterThanOrEqual(FramePace.full.rates(limit, isTouched: true)!.highest, 30, "a finger sees its movement")
        }
    }

    // MARK: When it comes back

    func testItGoesDownAtOnceAndComesUpAfterHalfAMinute() {
        var k = DrawKeeper()
        k.hear(.nominal, isLowPower: false, at: 0)
        XCTAssertNil(k.due)
        k.hear(.serious, isLowPower: false, at: 100)
        XCTAssertEqual(k.limit.rate, 30)
        k.hear(.nominal, isLowPower: false, at: 200)
        XCTAssertEqual(k.limit.rate, 30)
        XCTAssertEqual(k.due!, 230, accuracy: 1e-9)
        k.hear(.nominal, isLowPower: false, at: 229.9)
        XCTAssertEqual(k.limit.rate, 30)
        k.hear(.nominal, isLowPower: false, at: 230)
        XCTAssertEqual(k.limit, DrawLimit())
        XCTAssertNil(k.due)
    }

    func testItDoesNotFlap() {
        var k = DrawKeeper(), changes = 0
        for i in 0..<60 {
            let before = k.limit
            k.hear(i % 2 == 0 ? .fair : .nominal, isLowPower: false, at: Double(i) * 10)
            if k.limit != before { changes += 1 }
        }
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(k.limit.rate, 60)
    }

    func testItComesUpOnlyAsFarAsTheWholeHalfMinuteAllows() {
        var k = DrawKeeper()
        k.hear(.critical, isLowPower: false, at: 0)
        k.hear(.nominal, isLowPower: false, at: 10)
        k.hear(.fair, isLowPower: false, at: 30)
        k.hear(.nominal, isLowPower: false, at: 35)
        XCTAssertEqual(k.limit.heat, .critical)
        k.hear(.nominal, isLowPower: false, at: 40)
        XCTAssertEqual(k.limit.heat, .fair)
        XCTAssertEqual(k.due!, 65, accuracy: 1e-9)
        k.hear(.nominal, isLowPower: false, at: 65)
        XCTAssertEqual(k.limit.heat, .nominal)
    }

    func testLowPowerModeWaitsToo() {
        var k = DrawKeeper()
        k.hear(.nominal, isLowPower: true, at: 0)
        XCTAssertEqual(k.limit.rate, 60)
        k.hear(.nominal, isLowPower: false, at: 5)
        XCTAssertEqual(k.limit.rate, 60)
        XCTAssertEqual(k.due!, 35, accuracy: 1e-9)
        k.hear(.nominal, isLowPower: false, at: 35)
        XCTAssertEqual(k.limit.rate, 120)
    }

    func testItSaysWhy() {
        XCTAssertEqual(DrawLimit().words, "full speed")
        for heat in [PhoneHeat.fair, .serious, .critical] {
            XCTAssertEqual(DrawLimit(heat: heat, isLowPower: false).words, "slower, phone is warm")
            XCTAssertEqual(DrawLimit(heat: heat, isLowPower: true).words, "slower, phone is warm")
        }
        XCTAssertEqual(DrawLimit(heat: .nominal, isLowPower: true).words, "slower, Low Power Mode")
    }

    // MARK: At rest

    /// The view's own loop, without a view: what it asks, in its order.
    private struct Stage {
        let engine = SceneEngine()
        var figure = FigureMotion(), pacer = FramePacer()
        var watts: Double?, level = 2, preview: Double?, percent: Int?
        var tilt = 0.0, calm = false, flows = true

        mutating func settle(_ dt: Double = 0) {
            _ = pacer.update(visible: true, paused: false, still: engine.isStill && figure.isStill,
                             flows: engine.lightFlows || figure.hasWaves, dt: dt)
        }
        mutating func frame(_ dt: Double) {
            engine.step(dt, SceneInputs(watts: watts, level: level, previewLevel: preview, tiltX: tilt, tiltY: tilt,
                                        reduceMotion: calm, flows: flows))
            figure.step(min(dt, 0.05), visible: engine.showsFigure && percent != nil, tilt: tilt, reduceMotion: calm, flows: flows)
            settle(dt)
        }
        mutating func run(_ seconds: Double) {
            var t = 0.0
            while t < seconds {
                let dt = pacer.pace == .idle ? FramePace.idleStep : pacer.pace == .slow ? 1.0 / 30 : 1.0 / 120
                frame(dt)
                t += dt
            }
        }
        /// One look, as the idle drawing takes four times a second, and at once when somebody wakes it.
        mutating func look() { frame(FramePace.idleStep) }
    }

    private func resting(_ change: (inout Stage) -> Void = { _ in }) -> Stage {
        var s = Stage()
        change(&s)
        s.run(12)
        XCTAssertEqual(s.pacer.pace, .idle)
        return s
    }

    func testWithoutABikeTheDrawingRests() {
        _ = resting()
        _ = resting { $0.engine.go(.battery) }
        _ = resting { $0.engine.go(.power) }
        _ = resting { $0.engine.setApart(true) }
        _ = resting { $0.calm = true }
        // The number is there, but its waves are not.
        _ = resting { $0.calm = true; $0.percent = 60 }
        // No light on the wire is drawn at the front wheel.
        _ = resting { $0.engine.go(.rides); $0.watts = 500 }
        // Too hot for light that flows.
        _ = resting { $0.flows = false; $0.watts = 900; $0.percent = 60 }
    }

    func testARestIsALookFourTimesASecond() {
        XCTAssertEqual(FramePace.idleStep, 0.25)
    }

    /// Everything that can move the drawing, one by one. A look is enough to notice each.
    func testWhateverMovesTheDrawingWakesIt() {
        let engineOnly: [(String, (inout Stage) -> Void)] = [
            ("another place", { $0.engine.go(.power) }), ("home again", { $0.engine.go(.bike) }),
            ("apart", { $0.engine.setApart(true) }), ("opening", { $0.engine.open() }),
            ("a finger", { _ = $0.engine.touch(SceneTouch(phase: .began, id: 1, x: 200, y: 400)) }),
            ("two fingers", {
                _ = $0.engine.touch(SceneTouch(phase: .began, id: 1, x: 150, y: 400))
                _ = $0.engine.touch(SceneTouch(phase: .began, id: 2, x: 250, y: 400))
            }),
        ]
        for (what, change) in engineOnly {
            var s = resting { $0.engine.go(.battery) }
            change(&s)
            s.settle()
            XCTAssertEqual(s.pacer.pace, .full, "\(what): without waiting for a look")
        }
        let given: [(String, FramePace, (inout Stage) -> Void)] = [
            ("tilt", .full, { $0.tilt = 0.15 }), ("the number comes", .full, { $0.percent = 80 }),
            ("current on the wire", .slow, { $0.watts = 300 }), ("no current, but a reading", .slow, { $0.watts = 0 }),
        ]
        for (what, pace, change) in given {
            var s = resting()
            change(&s)
            s.look()
            XCTAssertEqual(s.pacer.pace, pace, what)
        }
        // The motor's rings turn only where they are drawn.
        var rings = resting { $0.engine.go(.power) }
        rings.level = 3
        rings.look()
        XCTAssertEqual(rings.pacer.pace, .full, "the bike's level")
        rings = resting { $0.engine.go(.power) }
        rings.preview = 3
        rings.look()
        XCTAssertEqual(rings.pacer.pace, .full, "the level in hand")
        var gone = resting { $0.calm = true; $0.percent = 60 }
        gone.calm = false
        gone.look()
        XCTAssertNotEqual(gone.pacer.pace, .idle, "Reduce Motion goes off")
        var cool = resting { $0.flows = false; $0.watts = 900 }
        cool.flows = true
        cool.look()
        XCTAssertEqual(cool.pacer.pace, .slow, "the phone has cooled down")
        // A new size is drawn by the look itself. Nothing glides there.
        var turned = resting()
        turned.engine.layout = BladeLayout(width: 375, height: 667, top: 20, bottom: 0)
        let before = turned.engine.viewProjection
        turned.look()
        XCTAssertEqual(turned.engine.viewProjection, before)
    }

    func testATremblingHandLetsItRest() {
        var s = resting()
        for i in 0..<200 {
            s.tilt = i % 2 == 0 ? 0.02 : -0.005
            s.look()
            XCTAssertEqual(s.pacer.pace, .idle)
        }
    }

    func testTooHotTheLightStandsStill() {
        var s = Stage()
        s.watts = 900
        s.flows = false
        s.run(1)
        let lines = s.engine.dynamicLines
        s.run(1)
        XCTAssertEqual(lines.count, s.engine.dynamicLines.count)
        XCTAssertEqual(lines.map(\.l0), s.engine.dynamicLines.map(\.l0))
        var figure = FigureMotion()
        for _ in 0..<60 { figure.step(1.0 / 60, visible: true, tilt: 0, reduceMotion: false, flows: false) }
        XCTAssertEqual(figure.phases, SIMD2(0, 0))
    }
}
