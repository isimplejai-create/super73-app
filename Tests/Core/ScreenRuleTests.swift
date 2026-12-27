import XCTest

/// What the screens work out before they draw: colours, digits, the chart, the ruler's light and freshness.
final class ScreenRuleTests: XCTestCase {
    private func sample(_ t: Double, _ amps: Double, volts: Double = 50) -> PowerSample {
        PowerSample(t: t, mV: Int(volts * 1000), mA: -Int((amps * 1000).rounded()))
    }

    private func log(_ samples: [PowerSample]) -> PowerLog {
        var log = PowerLog()
        for s in samples { XCTAssertTrue(log.add(s)) }
        return log
    }

    // MARK: Colours

    func testContrastOfBlackAndWhiteIs21() {
        XCTAssertEqual(Contrast.ratio(SIMD3(0, 0, 0), SIMD3(1, 1, 1)), 21, accuracy: 1e-6)
        XCTAssertEqual(Contrast.ratio(SIMD3(1, 1, 1), SIMD3(0, 0, 0)), 21, accuracy: 1e-6)
    }

    func testEveryTextColourIsReadableOnBlack() {
        for c in [BladeInk.ink, BladeInk.muted, BladeInk.white, BladeInk.sun] + SceneEngine.levelColors {
            XCTAssertGreaterThanOrEqual(Contrast.ratio(c, SIMD3(0, 0, 0)), 4.5, "\(c)")
        }
    }

    // MARK: Size of text

    func testNumberIsAsLargeAsFits() {
        XCTAssertEqual(TextFit.size(slots: 2, width: 160, height: 1000), 200, accuracy: 0.6)
        XCTAssertEqual(TextFit.size(slots: 2, width: 1000, height: 68.8), 100, accuracy: 0.1)
        // The same number always gets the same size: 9 and 10 mph must not jump.
        XCTAssertEqual(TextFit.slots("9", atLeast: 2), 2)
        XCTAssertEqual(TextFit.slots("104", atLeast: 2), 3)
        XCTAssertEqual(TextFit.slots("25.7", atLeast: 1), 3.6, accuracy: 0.01)
    }

    func testLargeTextGetsTheColumn() {
        XCTAssertFalse(TextFit.needsColumn(scale: 1))
        XCTAssertFalse(TextFit.needsColumn(scale: 19.0 / 17))
        XCTAssertTrue(TextFit.needsColumn(scale: 21.0 / 17))
        XCTAssertTrue(TextFit.needsColumn(scale: 53.0 / 17))
        XCTAssertEqual(TextFit.scale(53.0 / 17, atMost: 2.2), 2.2)
        XCTAssertEqual(TextFit.scale(0.8, atMost: 2.2), 1, "small text is already as small as it is readable here")
    }

    // MARK: Digits

    func testWheelTakesTheShortWay() {
        XCTAssertEqual(DigitRoll.target(from: 9, to: 0), 10)
        XCTAssertEqual(DigitRoll.target(from: 0, to: 9), -1)
        XCTAssertEqual(DigitRoll.target(from: 12, to: 4), 14)
        XCTAssertEqual(DigitRoll.target(from: 3, to: 3), 3)
        XCTAssertEqual(DigitRoll.target(from: -1, to: 8), -2)
    }

    func testDigitsOnAWheel() {
        XCTAssertEqual(DigitRoll.shown(at: 9.25).upper, 9)
        XCTAssertEqual(DigitRoll.shown(at: 9.25).lower, 0)
        XCTAssertEqual(DigitRoll.shown(at: 9.25).part, 0.25, accuracy: 1e-9)
        XCTAssertEqual(DigitRoll.shown(at: -0.5).upper, 9)
        XCTAssertEqual(DigitRoll.shown(at: -0.5).lower, 0)
    }

    func testEachDigitLandsAfterTheOneBefore() {
        // Counted from the right, as the mockup did: a softer spring lands later.
        XCTAssertEqual(DigitRoll.stiffness(fromRight: 1), 188)
        XCTAssertGreaterThan(DigitRoll.stiffness(fromRight: 1), DigitRoll.stiffness(fromRight: 2))
        XCTAssertGreaterThan(DigitRoll.stiffness(fromRight: 9), 0)
    }

    // MARK: The ruler's light

    func testRulerLightIsNewestAtTheTopAndFades() {
        let now = 100.0
        let marks = RulerLight.marks(log((0...80).map { sample(20 + Double($0), 50) }), now: now)
        XCTAssertEqual(marks.count, RulerLight.count)
        XCTAssertEqual(marks.first!!.fade, 0.28, accuracy: 1e-9, "the bottom is 60 s old")
        XCTAssertEqual(marks.last!!.fade, 1, accuracy: 1e-9, "the top is now")
        XCTAssertEqual(marks.last!!.amount, 1, accuracy: 1e-9)
        for (a, b) in zip(marks, marks.dropFirst()) { XCTAssertLessThan(a!.fade, b!.fade) }
    }

    func testRulerLightIsPlainInAGapAndAtZero() {
        // Readings from 40 s to 20 s ago, silence, then the last 10 s at nothing.
        let now = 100.0
        let old = (0...20).map { sample(60 + Double($0), 25) }
        let idle = (0...10).map { sample(90 + Double($0), 0) }
        let marks = RulerLight.marks(log(old + idle), now: now)
        func mark(_ ago: Double) -> RulerLight.Mark? { marks[Int(((1 - ago / 60) * 140).rounded())] }
        XCTAssertNotNil(mark(30))
        XCTAssertEqual(mark(30)!.amount, 0.5, accuracy: 1e-6)
        XCTAssertNil(mark(15), "nothing was heard then")
        XCTAssertNil(mark(3), "no current, no light")
        XCTAssertNil(mark(55), "before the first reading")
    }

    func testRulerLightHasNoChargingAndATop() {
        XCTAssertNil(RulerLight.marks(log([sample(99, -3), sample(100, -3), sample(101, -3)]), now: 101).last!)
        XCTAssertEqual(RulerLight.marks(log([sample(99, 90), sample(100, 90), sample(101, 90)]), now: 101).last!!.amount, 1.05)
    }

    // MARK: The chart

    private let frame = ChartFrame(x0: 16, y0: 100, x1: 316, y1: 200)

    func testChartEndsWhereTheLineIsNow() {
        let shape = ChartShape(log((0...70).map { sample(Double($0), 29) }), series: .amps, now: 70, in: frame)
        XCTAssertEqual(shape.runs.count, 1)
        // The oldest reading in sight is at the left edge, "now" is 1.3 s ago.
        XCTAssertEqual(frame.x(at: 70 - PowerLog.lag, now: 70), 316, accuracy: 1e-9)
        XCTAssertEqual(frame.x(at: 70 - PowerLog.lag - 60, now: 70), 16, accuracy: 1e-9)
        XCTAssertEqual(frame.y(29, .amps), 150, accuracy: 1e-9)
        for p in shape.points { XCTAssertTrue(p.x >= 16 && p.x <= 316) }
        XCTAssertEqual(shape.points.count, 60)
        XCTAssertGreaterThanOrEqual(shape.runs[0].last!.x, 316, "the line reaches the edge")
        XCTAssertLessThanOrEqual(shape.runs[0].first!.x, 16)
    }

    func testChartIsNotJoinedAcrossThreeSeconds() {
        let shape = ChartShape(log([sample(50, 10), sample(51, 10), sample(54, 20), sample(55, 20)]), series: .amps, now: 56,
                               in: frame)
        XCTAssertEqual(shape.runs.count, 2)
        XCTAssertEqual(shape.runs[0].last!.x, frame.x(at: 51, now: 56), accuracy: 1e-9, "stops at its last reading")
    }

    func testChartStopsAfterSilence() {
        let l = log([sample(50, 10), sample(51, 10)])
        // For less than 3 s the last value is drawn on, then the line ends at its last reading.
        XCTAssertEqual(ChartShape(l, series: .amps, now: 54.2, in: frame).runs[0].last!.x, 316, accuracy: 1e-9)
        XCTAssertEqual(ChartShape(l, series: .amps, now: 55.4, in: frame).runs[0].last!.x, frame.x(at: 51, now: 55.4),
                       accuracy: 1e-9)
        XCTAssertTrue(ChartShape(l, series: .amps, now: 200, in: frame).runs.isEmpty)
        XCTAssertTrue(ChartShape(PowerLog(), series: .amps, now: 200, in: frame).runs.isEmpty)
    }

    func testChartStaysInItsFrame() {
        XCTAssertEqual(frame.y(-4, .amps), 200, "charging lies on the line of zero")
        XCTAssertEqual(frame.y(99, .amps), 100)
        XCTAssertEqual(frame.y(40, .volts), 200)
    }

    func testScrubFindsRealReadings() {
        let l = log((0...70).map { sample(Double($0), Double($0)) })
        let t = frame.time(atX: 166, now: 70)
        XCTAssertEqual(t, 70 - PowerLog.lag - 30, accuracy: 1e-9)
        XCTAssertEqual(ChartShape.reading(l, atX: 166, now: 70, in: frame)?.t, 39)
        XCTAssertEqual(ChartShape.reading(l, atX: -900, now: 70, in: frame)?.t, 9)
        XCTAssertEqual(ChartShape.reading(l, atX: 900, now: 70, in: frame)?.t, 68)
        XCTAssertNil(ChartShape.reading(PowerLog(), atX: 166, now: 70, in: frame))
    }

    func testPeakIsOneOfTheReadingsInSight() {
        let l = log([sample(1, 52), sample(20, 12), sample(40, 31.5), sample(69.5, 50)])
        let peak = ChartShape(l, series: .amps, now: 70, in: frame).peak
        XCTAssertEqual(peak?.t, 40, "one is too old, one is not drawn yet")
    }

    func testChartIsSpoken() {
        let l = log((0...70).map { sample(Double($0), $0 == 50 ? 41.2 : 25.7) })
        XCTAssertEqual(ChartShape.spoken(l, series: .amps, now: 70),
                       "Now 25.7 A. Highest in the last 60 seconds 41.2 A, 20 seconds ago.")
        XCTAssertEqual(ChartShape.spoken(l, series: .amps, now: 75),
                       "No reading now. Highest in the last 60 seconds 41.2 A, 25 seconds ago.")
        XCTAssertEqual(ChartShape.spoken(PowerLog(), series: .amps, now: 70), "No readings in the last 60 seconds.")
    }

    // MARK: Speed and the riding screen

    func testSpeedIsGPSFirstThenTheDisplay() {
        var w = RideWatch()
        XCTAssertNil(w.speed(at: 0))
        w.display(kmh: 20, at: 0)
        XCTAssertEqual(w.speed(at: 1)?.source, .display)
        w.gps(mps: 5, at: 1)
        XCTAssertEqual(w.speed(at: 2)?.source, .gps)
        XCTAssertEqual(w.speed(at: 2)!.kmh, 18, accuracy: 1e-9)
    }

    func testSpeedIsFreshForFiveSeconds() {
        var w = RideWatch()
        w.gps(mps: 5, at: 10)
        XCTAssertNotNil(w.gpsKmh(at: 14.9))
        XCTAssertNil(w.gpsKmh(at: 15))
        XCTAssertNil(w.gpsKmh(at: 9), "the clock went back, so its age is unknown")
        w.display(kmh: 18, at: 12)
        XCTAssertEqual(w.speed(at: 16)?.source, .display)
        XCTAssertNil(w.speed(at: 17))
    }

    func testRidingGoesOnThroughAShortSilence() {
        var w = RideWatch()
        w.gps(mps: 5, at: 0)
        XCTAssertTrue(w.update(now: 0, linked: true, blocked: false))
        XCTAssertTrue(w.update(now: 8, linked: true, blocked: false))
    }

    func testRidingScreenOnlyComesWithABike() {
        // A walk or a drive with the phone in the pocket is not a ride.
        var w = RideWatch()
        for t in 0...20 {
            w.gps(mps: 15, at: Double(t))
            XCTAssertFalse(w.update(now: Double(t), linked: false, blocked: false))
        }
        XCTAssertTrue(w.update(now: 20, linked: true, blocked: false))
        // Once on, a lost link does not take it away while the bike rolls.
        for t in 21...40 {
            w.gps(mps: 5, at: Double(t))
            XCTAssertTrue(w.update(now: Double(t), linked: false, blocked: false))
        }
        for t in 41...45 {
            w.gps(mps: 0, at: Double(t))
            _ = w.update(now: Double(t), linked: false, blocked: false)
        }
        XCTAssertFalse(w.isRiding)
        w.gps(mps: 5, at: 46)
        XCTAssertFalse(w.update(now: 46, linked: false, blocked: false))
    }

    func testSpeedIsAsOldAsItsMeasurement() {
        var w = RideWatch()
        w.gps(mps: 5, at: 10, age: 4)
        XCTAssertNotNil(w.gpsKmh(at: 10.9))
        XCTAssertNil(w.gpsKmh(at: 11))
        w.gps(mps: 6, at: 12, age: 0)
        w.gps(mps: 1, at: 12.5, age: 3)
        XCTAssertEqual(w.gpsKmh(at: 13)!, 21.6, accuracy: 1e-9, "a late older one changes nothing")
        w.gps(mps: 7, at: 13, age: -2)
        XCTAssertNotNil(w.gpsKmh(at: 13), "a phone clock that is ahead does not put it in the future")
    }

    // MARK: Awake

    func testPhoneStaysAwakeForRidingAndForTheWheelieScreen() {
        XCTAssertTrue(StayAwake.wanted(isRiding: true, isWheelieOpen: false))
        XCTAssertTrue(StayAwake.wanted(isRiding: false, isWheelieOpen: true))
        XCTAssertTrue(StayAwake.wanted(isRiding: true, isWheelieOpen: true))
        XCTAssertFalse(StayAwake.wanted(isRiding: false, isWheelieOpen: false))
    }

    func testWhateverOrderTheScreensComeAndGoTheNextLookIsRight() {
        // Build 8's wheelie screen sets it by itself when it comes and goes, before or after the riding screen.
        for before in [false, true] {
            for riding in [false, true] {
                for wheelie in [false, true] {
                    var phone = before
                    if let fix = StayAwake.change(from: phone, isRiding: riding, isWheelieOpen: wheelie) { phone = fix }
                    XCTAssertEqual(phone, riding || wheelie)
                    XCTAssertNil(StayAwake.change(from: phone, isRiding: riding, isWheelieOpen: wheelie))
                }
            }
        }
    }

    // MARK: Answers to a step

    func testTheSameAnswerTwiceIsTwoAnswers() {
        var n = Notices()
        n.heard("Wait a few seconds before +4.")
        XCTAssertEqual(n.count, 1)
        XCTAssertEqual(n.shown, "Wait a few seconds before +4.")
        n.putAway()
        XCTAssertNil(n.shown)
        n.heard("Wait a few seconds before +4.")
        XCTAssertEqual(n.count, 2, "the level control waits for this number, not for other words")
        XCTAssertEqual(n.shown, "Wait a few seconds before +4.")
    }

    func testANoticeThatStillStandsShowsAgainAtTheNextStep() {
        var n = Notices()
        n.heard("The assist buttons stay off until it answers.")
        n.putAway()
        n.stepped()
        XCTAssertEqual(n.shown, "The assist buttons stay off until it answers.")
        n.heard(nil)
        XCTAssertNil(n.shown)
        XCTAssertEqual(n.count, 1, "good news is not a refusal")
        n.stepped()
        XCTAssertNil(n.shown)
    }

    /// The bike connects again by itself in a second, and a warning about its level must outlast that.
    func testAConnectionThatComesAndGoesKeepsAWarning() {
        var n = Notices()
        n.heard("Wait a few seconds before +4.")
        n.linkEnded()
        XCTAssertNil(n.shown, "it was about a step of the last connection")
        n.tell("The bike may not be at level 0.", lasts: true)
        for _ in 0..<4 { n.linkEnded() }
        XCTAssertEqual(n.shown, "The bike may not be at level 0.")
        n.heard(nil)
        n.linkEnded()
        XCTAssertNil(n.shown)
        n.tell("Unlock code sent.")
        n.linkEnded()
        XCTAssertNil(n.shown, "a bike that was switched off is locked again")
    }

    func testNewsThatIsNoAnswerIsNoRefusal() {
        var n = Notices()
        n.tell("Unlock code sent.")
        XCTAssertEqual(n.shown, "Unlock code sent.")
        XCTAssertEqual(n.count, 0)
        n.putAway()
        XCTAssertNil(n.shown)
    }

    func testAStepIsConfirmedOnlyByItsOwnLevel() {
        var w = LevelWait()
        w.ask(3, from: 2, now: 0)
        XCTAssertFalse(w.reported(2))
        XCTAssertTrue(w.reported(3))
        XCTAssertFalse(w.reported(4), "nobody asked here for that")
        w.ask(3, from: 2, now: 0)
        XCTAssertFalse(w.reported(1))
        w.ask(3, from: 2, now: 0)
        w.refused()
        XCTAssertFalse(w.reported(3))
    }

    func testLostLinkEndsRiding() {
        var w = RideWatch()
        w.gps(mps: 5, at: 0)
        XCTAssertTrue(w.update(now: 0, linked: true, blocked: false))
        XCTAssertTrue(w.update(now: 4.9, linked: false, blocked: false))
        XCTAssertFalse(w.update(now: 5, linked: false, blocked: false))
    }

    func testRidingDoesNotStayForeverWithoutASpeed() {
        // The riding screen has no controls, so nobody could leave it.
        var w = RideWatch()
        w.gps(mps: 5, at: 0)
        XCTAssertTrue(w.update(now: 0, linked: true, blocked: false))
        for t in 1...29 { XCTAssertTrue(w.update(now: Double(t), linked: true, blocked: false)) }
        XCTAssertFalse(w.update(now: 30, linked: true, blocked: false))
    }

    func testRidingLeavesThreeSecondsAfterStopping() {
        var w = RideWatch()
        w.gps(mps: 5, at: 0)
        XCTAssertTrue(w.update(now: 0, linked: true, blocked: false))
        for t in 1...3 {
            w.gps(mps: 0, at: Double(t))
            XCTAssertTrue(w.update(now: Double(t), linked: true, blocked: false))
        }
        w.gps(mps: 0, at: 4)
        XCTAssertFalse(w.update(now: 4, linked: true, blocked: false))
    }

    func testWheelieScreenIsNeverCovered() {
        var w = RideWatch()
        w.gps(mps: 9, at: 0)
        XCTAssertFalse(w.update(now: 0, linked: true, blocked: true))
        XCTAssertTrue(w.update(now: 0.1, linked: true, blocked: false))
        XCTAssertFalse(w.update(now: 0.2, linked: true, blocked: true))
    }

    // MARK: Leaving the riding screen by hand

    /// A display that says 20 km/h for ever, on a phone without GPS.
    private func stuck() -> RideWatch {
        var w = RideWatch()
        w.display(kmh: 20, at: 0)
        XCTAssertTrue(w.update(now: 0, linked: true, blocked: false))
        return w
    }

    func testAHoldOfASecondLeaves() {
        var w = stuck()
        w.touch(isDown: true, at: 10)
        XCTAssertTrue(w.isTouched)
        for t in [10.0, 10.5, 10.99] {
            w.display(kmh: 20, at: t)
            XCTAssertTrue(w.update(now: t, linked: true, blocked: false))
        }
        XCTAssertFalse(w.update(now: 11, linked: true, blocked: false))
        XCTAssertFalse(w.isTouched)
        for t in 12...100 {
            w.display(kmh: 20, at: Double(t))
            XCTAssertFalse(w.update(now: Double(t), linked: true, blocked: false))
        }
        for t in 101...104 {
            w.display(kmh: 0, at: Double(t))
            XCTAssertFalse(w.update(now: Double(t), linked: true, blocked: false))
        }
        w.display(kmh: 20, at: 105)
        XCTAssertTrue(w.update(now: 105, linked: true, blocked: false))
    }

    func testAShortTouchDoesNothing() {
        var w = stuck()
        for t in [1.0, 2, 3, 4] {
            w.touch(isDown: true, at: t)
            w.touch(isDown: false, at: t + 0.9)
            w.display(kmh: 20, at: t + 0.95)
            XCTAssertTrue(w.update(now: t + 0.95, linked: true, blocked: false), "short touches do not add up")
        }
    }

    func testAFingerFromBeforeDoesNotLeaveTheNextRide() {
        var w = RideWatch()
        w.touch(isDown: true, at: 0)
        w.gps(mps: 9, at: 5)
        XCTAssertTrue(w.update(now: 5, linked: true, blocked: false))
        XCTAssertFalse(w.isTouched)
        // Down when the ride ends, and never up.
        w.touch(isDown: true, at: 6)
        XCTAssertFalse(w.update(now: 6.1, linked: true, blocked: true))
        w.gps(mps: 9, at: 60)
        XCTAssertTrue(w.update(now: 60, linked: true, blocked: false))
        XCTAssertTrue(w.update(now: 62, linked: true, blocked: false))
    }

    func testVoiceOverLeavesAtOnce() {
        var w = stuck()
        w.leave()
        XCTAssertFalse(w.isRiding)
        w.display(kmh: 20, at: 1)
        XCTAssertFalse(w.update(now: 1, linked: true, blocked: false))
    }

    /// The bike goes and comes back while it is left. The speed it stood still with counts, link or not.
    func testStandingWithoutTheBikeEndsTheWait() {
        var w = stuck()
        w.leave()
        for t in 1...5 {
            w.gps(mps: 0, at: Double(t))
            XCTAssertFalse(w.update(now: Double(t), linked: false, blocked: false))
        }
        w.gps(mps: 6, at: 6)
        XCTAssertTrue(w.update(now: 6, linked: true, blocked: false))
    }

    func testTheWordsForAFingerStandBetweenSpeedAndLevel() {
        for (width, height, top, bottom) in [(375.0, 667.0, 20.0, 0.0), (320, 568, 20, 0), (402, 874, 62, 34)] {
            let layout = BladeLayout(width: width, height: height, top: top, bottom: bottom)
            let g = RidingGrid(layout, slots: 2)
            XCTAssertLessThanOrEqual(FontWidths.width(RideWatch.holdWords, 20, "Medium"), width - 2 * ScreenGrid.margin)
            XCTAssertGreaterThanOrEqual(g.hold - 0.69 * 20, g.unit + 0.2 * 28 + 12)
            XCTAssertLessThanOrEqual(g.hold + 0.2 * 20, g.pair - TextFit.cap * g.pairSize - 12)
        }
    }

    // MARK: The level after a slide

    func testJawsWaitForTheBike() {
        var w = LevelWait()
        XCTAssertEqual(w.jaws(level: 2, now: 0), 2)
        w.ask(3, from: 2, now: 0)
        XCTAssertEqual(w.jaws(level: 2, now: 1), 3)
        XCTAssertEqual(w.jaws(level: 3, now: 1), 3)
        w.reported(3)
        XCTAssertEqual(w.jaws(level: 1, now: 1.1), 1, "what the bike says after that counts")
    }

    func testJawsGoBackWhenTheBikeDoesNotFollow() {
        var w = LevelWait()
        w.ask(3, from: 2, now: 0)
        XCTAssertEqual(w.jaws(level: 2, now: LevelWait.longest), 2)
        w.ask(3, from: 2, now: 10)
        w.refused()
        XCTAssertEqual(w.jaws(level: 2, now: 10.1), 2)
        w.ask(3, from: 2, now: 20)
        w.reported(2)
        XCTAssertEqual(w.jaws(level: 2, now: 20.1), 3, "the same level again is not an answer yet")
        XCTAssertEqual(w.jaws(level: nil, now: 20.1), nil)
    }

    // MARK: Tilt

    func testTiltIsMeasuredFromHowThePhoneIsHeld() {
        var t = TiltRest()
        func gravity(_ pitch: Double, _ side: Double = 0) -> (Double, Double, Double) {
            (sin(side), -sin(pitch) * cos(side), -cos(pitch) * cos(side))
        }
        let held = gravity(0.8)
        var out = t.update(held.0, held.1, held.2, dt: 1.0 / 30)
        XCTAssertEqual(out.x, 0, accuracy: 1e-9)
        XCTAssertEqual(out.y, 0, accuracy: 1e-9, "however it is held at first is level")
        let turned = gravity(0.8, 22 * .pi / 180)
        out = t.update(turned.0, turned.1, turned.2, dt: 0.001)
        XCTAssertEqual(out.x, 1, accuracy: 0.01)
        for _ in 0..<600 { out = t.update(turned.0, turned.1, turned.2, dt: 1.0 / 30) }
        XCTAssertEqual(out.x, 0, accuracy: 0.02, "held like that for long, it is the new rest")
        out = t.update(.nan, 0, 0, dt: 0.03)
        XCTAssertTrue(out.x.isFinite && out.y.isFinite)
        for _ in 0..<50 { out = t.update(0, 1, 0, dt: 0.03) }
        XCTAssertLessThanOrEqual(abs(out.y), 1.4)
    }

    func testClockGoesForward() {
        let a = RideClock.now
        let b = RideClock.now
        XCTAssertGreaterThanOrEqual(b, a)
        XCTAssertGreaterThanOrEqual(a, 0)
    }
}
