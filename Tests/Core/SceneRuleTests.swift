import Foundation
import XCTest

final class SceneRuleTests: XCTestCase {
    private let frame = 1.0 / 60.0
    private let phone = BladeLayout(width: 402, height: 874, top: 62, bottom: 34)

    private func inputs(watts: Double? = 500, level: Int = 2, preview: Double? = nil, tilt: Double = 0,
                        reduceMotion: Bool = false) -> SceneInputs {
        SceneInputs(watts: watts, level: level, previewLevel: preview, tiltX: tilt, tiltY: tilt, reduceMotion: reduceMotion)
    }

    private func engine(reduceMotion: Bool = false) -> SceneEngine {
        let engine = SceneEngine()
        engine.layout = phone
        engine.step(frame, inputs(reduceMotion: reduceMotion))
        _ = engine.takeEvents()
        return engine
    }

    private func run(_ engine: SceneEngine, _ seconds: Double, _ given: SceneInputs? = nil) {
        for _ in 0..<Int((seconds / frame).rounded()) { engine.step(frame, given ?? inputs()) }
    }

    @discardableResult
    private func touch(_ engine: SceneEngine, _ phase: SceneTouch.Phase, _ x: Double, _ y: Double, id: Int = 1) -> [SceneEvent] {
        engine.touch(SceneTouch(phase: phase, id: id, x: x, y: y))
    }

    private func tap(_ engine: SceneEngine, _ x: Double, _ y: Double) -> [SceneEvent] {
        touch(engine, .began, x, y) + touch(engine, .ended, x, y)
    }

    /// Two fingers side by side, from `near` to `far` points apart.
    private func pinch(_ engine: SceneEngine, _ near: Double, _ far: Double, last: SceneTouch.Phase = .ended) -> [SceneEvent] {
        var events = touch(engine, .began, 160 - near / 2, 380, id: 1)
        events += touch(engine, .began, 160 + near / 2, 380, id: 2)
        for i in 1...10 {
            let d = near + (far - near) * Double(i) / 10
            events += touch(engine, .moved, 160 - d / 2, 380, id: 1)
            events += touch(engine, .moved, 160 + d / 2, 380, id: 2)
            engine.step(frame, inputs())
        }
        events += touch(engine, last, 160 - far / 2, 380, id: 1)
        events += touch(engine, last, 160 + far / 2, 380, id: 2)
        return events
    }

    // MARK: - Layout

    func testSafeAreasOnlyMoveTheDrawing() {
        let plain = BladeLayout(width: 402, height: 778, top: 0, bottom: 0)
        XCTAssertEqual(phone.rulerX, 318)
        XCTAssertEqual(phone.scale, plain.scale)
        XCTAssertEqual(phone.centerY, plain.centerY + 62)
        XCTAssertEqual(phone.levelY, 874 - 34 - 50)
        let a = engine(), b = SceneEngine()
        b.layout = plain
        for place in Place.allCases where place != .bike {
            a.go(place)
            b.go(place)
            run(a, 1)
            run(b, 1)
            for p in [BikeModel.rearAxle, BikeModel.frontAxle, V3(0.6, 0.9, 0.2)] {
                XCTAssertEqual(a.project(p).x, b.project(p).x, accuracy: 0.05, "\(place)")
                XCTAssertEqual(a.project(p).y, b.project(p).y + 62, accuracy: 0.05, "\(place)")
            }
        }
    }

    func testTheRulerLinesUpWithTheBike() {
        let engine = engine()
        for x in [0, 0.525, 1.168] {
            XCTAssertEqual(engine.project(V3(x, 0.5, 0)).y, phone.rulerY(x), accuracy: 0.05)
        }
        XCTAssertEqual(phone.station(.power), phone.rulerY(0))
        XCTAssertEqual(phone.station(.rides), phone.rulerY(1.168))
        let down = [Place.rides, .wheelie, .battery, .controller, .power, .bike].map(phone.station)
        XCTAssertEqual(down, down.sorted())
    }

    func testAViewWithNoSizeYetIsHarmless() {
        let engine = SceneEngine()
        engine.layout = BladeLayout(width: 0, height: 0, top: 0, bottom: 0)
        engine.step(frame, inputs())
        XCTAssertGreaterThan(engine.layout.scale, 0)
        XCTAssertTrue(engine.project(V3(0, 0, 0)).x.isFinite)
        XCTAssertTrue(engine.eye.x.isFinite && engine.eye.y.isFinite && engine.eye.z.isFinite)
    }

    func testTheSameLayoutAgainDoesNotCutAFlightShort() {
        let engine = engine()
        engine.go(.power)
        run(engine, 0.1)
        let before = engine.viewProjection
        engine.layout = phone
        XCTAssertEqual(engine.viewProjection, before)
        XCTAssertFalse(engine.isStill)
    }

    // MARK: - Opening

    func testOpeningSweepsOnceAndSaysSo() {
        let engine = engine()
        engine.open()
        XCTAssertEqual(engine.openingT, 0)
        XCTAssertFalse(engine.isStill)
        XCTAssertLessThan(engine.scan.y, -0.5, "nothing is drawn before the line has passed")
        var last = engine.scan.y
        for _ in 0..<75 {
            engine.step(frame, inputs())
            XCTAssertGreaterThanOrEqual(engine.scan.y, last)
            last = engine.scan.y
        }
        XCTAssertNotNil(engine.openingT)
        XCTAssertEqual(engine.takeEvents(), [])
        run(engine, 0.2)
        XCTAssertNil(engine.openingT)
        XCTAssertEqual(engine.scan.y, 99)
        XCTAssertEqual(engine.takeEvents(), [.openingDone])
        run(engine, 1)
        XCTAssertEqual(engine.takeEvents(), [])
        XCTAssertTrue(engine.isStill)
    }

    func testOneTapEndsTheOpeningAndDoesNothingElse() {
        let engine = engine()
        engine.open()
        run(engine, 0.3)
        let hub = engine.project(BikeModel.rearAxle)
        XCTAssertEqual(touch(engine, .began, hub.x, hub.y), [.openingDone])
        XCTAssertNil(engine.openingT)
        XCTAssertEqual(engine.scan.y, 99)
        XCTAssertEqual(touch(engine, .ended, hub.x, hub.y), [])
        XCTAssertEqual(engine.place, .bike)
        XCTAssertEqual(tap(engine, hub.x, hub.y), [.went(.power)])
    }

    func testTheCutWaitsUntilTheScanIsNearlyDone() {
        let engine = engine()
        engine.open()
        var t = 0.0
        while let now = engine.openingT, now < 1.25 * 0.92 - frame {
            t = now
            XCTAssertLessThan(engine.cut.x, -0.36, "at \(now) s the scan still draws a whole bike")
            engine.step(frame, inputs())
        }
        XCTAssertGreaterThan(t, 1)
        run(engine, 2 * frame)
        XCTAssertNotNil(engine.openingT)
        XCTAssertGreaterThan(engine.cut.x, -0.6, "it comes in before the scan has ended")
        run(engine, 1.2)
        XCTAssertEqual(engine.cut.x, 0.76, accuracy: 1e-3)
    }

    func testSkippingShowsTheFinishedPicture() {
        let engine = engine()
        engine.open()
        run(engine, 0.3)
        engine.skipOpening()
        XCTAssertEqual(engine.cut.x, 0.76)
        XCTAssertEqual(engine.scan.y, 99)
        engine.step(frame, inputs())
        XCTAssertEqual(engine.cut.x, 0.76)
        XCTAssertTrue(engine.isStill)
    }

    func testGoingSomewhereDuringTheOpeningEndsIt() {
        let engine = engine()
        engine.open()
        run(engine, 0.3)
        engine.go(.battery)
        XCTAssertNil(engine.openingT)
        XCTAssertEqual(engine.takeEvents(), [.openingDone, .went(.battery)])
        engine.skipOpening()
        XCTAssertEqual(engine.takeEvents(), [], "nothing left to skip")
    }

    func testOpeningStartsFromTheWholeBikeAndSaysWhatChanged() {
        let engine = engine()
        engine.setApart(true)
        engine.go(.controller)
        run(engine, 1)
        _ = engine.takeEvents()
        engine.open()
        XCTAssertEqual(engine.place, .bike)
        XCTAssertFalse(engine.isApart)
        XCTAssertEqual(engine.takeEvents(), [.apart(false), .went(.bike)])
        XCTAssertEqual(engine.partMatrices[Part.hub.rawValue], .identity)
    }

    // MARK: - Taking apart

    /// How far each part goes (dirs.js, `Blade.out`), and its turn to leave (`order`).
    private let wayOut: [(Part, V3, Int)] = [
        (.shell, V3(0.05, 0.10, 0.26), 1), (.cells, V3(0.05, 0.10, -0.02), 2), (.lid, V3(0, -0.06, 0.30), 4),
        (.board, V3(0, -0.06, 0.06), 5), (.hub, V3(-0.02, 0, 0.34), 0), (.stator, V3(-0.02, 0, 0.12), 1),
        (.planet, V3(-0.02, 0, 0.23), 2), (.rear, V3(-0.30, 0, -0.06), 3), (.front, V3(0.34, -0.02, 0), 0),
        (.fork, V3(0.16, 0.02, 0), 1), (.bars, V3(0.18, 0.12, 0), 1), (.seat, V3(-0.08, 0.16, 0), 3),
        (.swing, V3(-0.10, -0.02, -0.02), 4), (.crank, V3(0, -0.14, 0.16), 2), (.lamp, V3(0.30, 0.14, 0), 0),
    ]

    private func moved(_ engine: SceneEngine, _ part: Part) -> V3 { engine.partPoint(V3(0, 0, 0), part) }

    func testEveryPartComesAllTheWayOffAndBack() {
        let engine = engine()
        for on in [true, false] {
            engine.setApart(on)
            XCTAssertFalse(engine.isStill)
            run(engine, 1.2)
            XCTAssertTrue(engine.isStill, "apart \(on), after 1.2 s")
            for (part, way, _) in wayOut {
                let left: V3 = moved(engine, part) - (on ? way : V3(0, 0, 0))
                XCTAssertLessThan(left.length, 1e-3, "\(part), apart \(on), after 1.2 s")
            }
            run(engine, 2)
            for (part, way, _) in wayOut {
                let left: V3 = moved(engine, part) - (on ? way : V3(0, 0, 0))
                XCTAssertLessThan(left.length, 1e-6, "\(part), apart \(on), at rest")
            }
            XCTAssertEqual(moved(engine, .frame), V3(0, 0, 0))
        }
    }

    func testPartsLeaveInTheirOrder() {
        let engine = engine()
        engine.setApart(true)
        run(engine, 0.1)
        func share(_ order: Int) -> [Double] {
            wayOut.filter { $0.2 == order }.map { moved(engine, $0.0).length / $0.1.length }
        }
        XCTAssertGreaterThan(share(0).min() ?? 0, 0.05)
        XCTAssertGreaterThan(share(0).min() ?? 0, share(5).max() ?? 1)
        XCTAssertEqual(share(5), [0], "the board is last")
    }

    func testLettingGoOfAPinchGoesOnFromWhereTheFingersWere() {
        let engine = engine()
        touch(engine, .began, 110, 380, id: 1)
        touch(engine, .began, 210, 380, id: 2)
        touch(engine, .moved, 243.4, 380, id: 2)
        run(engine, 1.5)
        let held = moved(engine, .hub).z
        XCTAssertEqual(held, 0.34 * 0.3 * 1.8, accuracy: 2e-3, "0.30 of the way")
        XCTAssertEqual(touch(engine, .ended, 243.4, 380, id: 2), [.apart(true)])
        touch(engine, .ended, 110, 380, id: 1)
        engine.step(frame, inputs())
        XCTAssertEqual(moved(engine, .hub).z, held, accuracy: 5e-3)
        XCTAssertEqual(moved(engine, .board), V3(0, 0, 0), "not its turn yet")
        run(engine, 1.2)
        XCTAssertEqual(moved(engine, .board).z, 0.06, accuracy: 1e-3)
    }

    func testTwoFingersCatchTheBikeWhileItComesApart() {
        let engine = engine()
        engine.setApart(true)
        run(engine, 0.1)
        _ = engine.takeEvents()
        touch(engine, .began, 110, 380, id: 1)
        touch(engine, .began, 210, 380, id: 2)
        run(engine, 1)
        XCTAssertLessThan(moved(engine, .hub).z, 0.25, "held where they caught it")
        XCTAssertGreaterThan(moved(engine, .hub).z, 0.1)
        XCTAssertEqual(touch(engine, .ended, 210, 380, id: 2), [], "they did not pinch, so it goes on")
        touch(engine, .ended, 110, 380, id: 1)
        run(engine, 1.2)
        XCTAssertTrue(engine.isApart)
        XCTAssertEqual(moved(engine, .hub).z, 0.34, accuracy: 1e-3)
    }

    /// Between the top line and the readings, and left of the ruler.
    func testTheBikeInPiecesStaysOnTheScreen() {
        var low: [Part: V3] = [:], high: [Part: V3] = [:]
        for line in BikeModel.shared.lines {
            guard let part = Part(rawValue: Int(line.part)) else { continue }
            for p in [V3(Double(line.a.0), Double(line.a.1), Double(line.a.2)), V3(Double(line.b.0), Double(line.b.1), Double(line.b.2))] {
                low[part] = low[part].map { V3(min($0.x, p.x), min($0.y, p.y), min($0.z, p.z)) } ?? p
                high[part] = high[part].map { V3(max($0.x, p.x), max($0.y, p.y), max($0.z, p.z)) } ?? p
            }
        }
        for (width, height, top, bottom) in [(393.0, 852.0, 59.0, 34.0), (402, 874, 62, 34), (375, 667, 20, 0)] {
            let engine = SceneEngine()
            engine.layout = BladeLayout(width: width, height: height, top: top, bottom: bottom)
            engine.setApart(true)
            run(engine, 3)
            var points = Part.allCases.map { part -> (String, V3, Part) in
                ("\(part)", ((low[part] ?? V3(0, 0, 0)) + (high[part] ?? V3(0, 0, 0))) * 0.5, part)
            }
            for (part, axle, radius) in [(Part.rear, BikeModel.rearAxle, 0.318), (.front, BikeModel.frontAxle, 0.308)] {
                for i in 0..<36 {
                    let a = Double(i) / 18 * .pi
                    for z in [-0.06, 0.06] {
                        points.append(("\(part) tyre", axle + V3(cos(a) * radius, sin(a) * radius, z), part))
                    }
                }
            }
            for (name, p, part) in points {
                let q = engine.project(engine.partPoint(p, part)), what = "\(name) on \(Int(width)) x \(Int(height)): \(q)"
                XCTAssertGreaterThan(q.x, 0, what)
                XCTAssertLessThan(q.x, engine.layout.rulerX, what)
                XCTAssertGreaterThan(q.y, top + 52, what)
                XCTAssertLessThan(q.y, height - bottom - 124, what)
            }
        }
    }

    func testPinchOutPastTheMarkTakesItApart() {
        let short = engine()
        XCTAssertEqual(pinch(short, 100, 129), [], "0.26 of the way")
        XCTAssertFalse(short.isApart)
        run(short, 1.5)
        XCTAssertEqual(short.partMatrices[Part.hub.rawValue].c3.z, 0, accuracy: 1e-3, "it locks together again")

        let engine = engine()
        XCTAssertEqual(pinch(engine, 100, 133), [.apart(true)], "0.30 of the way")
        XCTAssertTrue(engine.isApart)
        run(engine, 1.5)
        XCTAssertEqual(engine.partMatrices[Part.hub.rawValue].c3.z, 0.34, accuracy: 1e-3)
    }

    func testPinchInPastTheMarkPutsItTogether() {
        let engine = engine()
        engine.setApart(true)
        XCTAssertEqual(engine.takeEvents(), [.apart(true)])
        run(engine, 1.5)
        XCTAssertEqual(pinch(engine, 200, 172), [], "still 0.76 apart")
        XCTAssertTrue(engine.isApart)
        XCTAssertEqual(pinch(engine, 200, 162), [.apart(false)], "0.68 apart")
        XCTAssertFalse(engine.isApart)
    }

    func testPartsFollowThePinchWhileFingersAreDown() {
        let engine = engine()
        touch(engine, .began, 110, 380, id: 1)
        touch(engine, .began, 210, 380, id: 2)
        touch(engine, .moved, 260, 380, id: 2)
        run(engine, 1)
        XCTAssertGreaterThan(engine.partMatrices[Part.hub.rawValue].c3.z, 0.1)
        XCTAssertFalse(engine.isApart, "not decided before the fingers lift")
        XCTAssertFalse(engine.isStill)
    }

    func testAThirdFingerDoesNotTakeOverAPinch() {
        let engine = engine()
        touch(engine, .began, 110, 380, id: 1)
        touch(engine, .began, 210, 380, id: 2)
        touch(engine, .began, 160, 600, id: 3)
        touch(engine, .moved, 200, 650, id: 3)
        XCTAssertEqual(touch(engine, .ended, 200, 650, id: 3), [])
        touch(engine, .moved, 260, 380, id: 2)
        XCTAssertEqual(touch(engine, .ended, 260, 380, id: 2), [.apart(true)])
        XCTAssertEqual(touch(engine, .ended, 110, 380, id: 1), [], "the finger that stays is not a tap")
    }

    func testAPinchTheSystemCancelsChangesNothing() {
        let engine = engine()
        XCTAssertEqual(pinch(engine, 100, 180, last: .cancelled), [])
        XCTAssertFalse(engine.isApart)
        run(engine, 1.5)
        XCTAssertTrue(engine.isStill)
    }

    func testTakingApartTwiceIsOneEvent() {
        let engine = engine()
        engine.setApart(true)
        engine.setApart(true)
        XCTAssertEqual(engine.takeEvents(), [.apart(true)])
    }

    // MARK: - Tapping parts

    private let parts: [(Place, V3, Part)] = [
        (.battery, V3(0.67, 0.79, 0), .shell), (.controller, V3(0.57, 0.525, 0), .lid),
        (.power, V3(0, 0.318, 0), .hub), (.rides, V3(1.168, 0.308, 0), .front), (.wheelie, V3(0.85, 1.06, 0), .bars),
    ]

    func testATapOnAPartFliesThereAndASecondTapComesBack() {
        for apart in [false, true] {
            for (place, point, part) in parts {
                let engine = engine()
                engine.setApart(apart)
                run(engine, 1.5)
                _ = engine.takeEvents()
                let at = engine.project(engine.partPoint(point, part))
                XCTAssertEqual(tap(engine, at.x, at.y), [.went(place)], "\(place), apart \(apart)")
                XCTAssertEqual(engine.place, place)
                run(engine, 1.5)
                let there = engine.project(engine.partPoint(point, part))
                XCTAssertEqual(tap(engine, there.x, there.y), [.went(.bike)], "\(place), apart \(apart)")
                XCTAssertEqual(engine.place, .bike)
            }
        }
    }

    func testATapCountsUpTo64PointsAway() {
        let engine = engine()
        let front = engine.project(BikeModel.frontAxle)
        XCTAssertEqual(tap(engine, front.x + 66, front.y), [])
        XCTAssertEqual(engine.place, .bike)
        XCTAssertEqual(tap(engine, front.x + 62, front.y), [.went(.rides)])
    }

    func testADragOrACancelledTouchIsNotATap() {
        let engine = engine()
        let hub = engine.project(BikeModel.rearAxle)
        touch(engine, .began, hub.x, hub.y)
        touch(engine, .moved, hub.x + 12, hub.y)
        touch(engine, .moved, hub.x, hub.y)
        XCTAssertEqual(touch(engine, .ended, hub.x, hub.y), [])
        touch(engine, .began, hub.x, hub.y)
        XCTAssertEqual(touch(engine, .cancelled, hub.x, hub.y), [])
        XCTAssertEqual(engine.place, .bike)
        XCTAssertEqual(touch(engine, .ended, hub.x, hub.y, id: 9), [], "a finger it never saw go down")
        XCTAssertEqual(touch(engine, .moved, hub.x, hub.y, id: 9), [])
    }

    func testGoingToTheSamePlaceComesBack() {
        let engine = engine()
        engine.go(.power)
        engine.go(.power)
        XCTAssertEqual(engine.takeEvents(), [.went(.power), .went(.bike)])
        engine.go(.bike)
        XCTAssertEqual(engine.place, .bike)
    }

    // MARK: - Moving

    func testEveryTripStartsAtOnceAndIsOverIn1200Milliseconds() {
        for from in Place.allCases {
            for to in Place.allCases where to != from {
                let engine = engine()
                if from != .bike { engine.go(from) }
                run(engine, 2)
                XCTAssertTrue(engine.isStill, "\(from)")
                let before = engine.viewProjection
                engine.go(to)
                XCTAssertFalse(engine.isStill)
                engine.step(frame, inputs())
                XCTAssertNotEqual(engine.viewProjection, before, "\(from) to \(to) starts on the next step")
                run(engine, 1.2 - frame)
                XCTAssertTrue(engine.isStill, "\(from) to \(to)")
                let settled = engine.project(BikeModel.bottomBracket)
                run(engine, 2)
                XCTAssertEqual(engine.project(BikeModel.bottomBracket).x, settled.x, accuracy: 1, "\(from) to \(to)")
                XCTAssertEqual(engine.project(BikeModel.bottomBracket).y, settled.y, accuracy: 1, "\(from) to \(to)")
            }
        }
    }

    func testSpinningTheBikeAndGoingHome() {
        let engine = engine()
        let before = engine.viewProjection
        touch(engine, .began, 60, 750)
        for i in 1...20 {
            touch(engine, .moved, 60 + Double(i) * 20, 750)
            engine.step(frame, inputs())
        }
        touch(engine, .ended, 460, 750)
        run(engine, 5)
        XCTAssertNotEqual(engine.viewProjection, before, "it stays where it was turned to")
        XCTAssertTrue(engine.isStill)
        engine.go(.bike)
        XCTAssertFalse(engine.isStill)
        run(engine, 1.2)
        XCTAssertTrue(engine.isStill)
        run(engine, 1)
        XCTAssertEqual(engine.project(BikeModel.frontAxle).y, phone.rulerY(1.168), accuracy: 0.1)
    }

    /// The mockup threw the bike with the speed the finger had before it stopped.
    func testAFingerThatHeldStillLeavesNoSpin() {
        let engine = engine()
        touch(engine, .began, 60, 750)
        for i in 1...10 {
            touch(engine, .moved, 60 + Double(i) * 10, 750)
            engine.step(frame, inputs())
        }
        run(engine, 0.3)
        let held = engine.viewProjection
        touch(engine, .ended, 160, 750)
        run(engine, 0.5)
        XCTAssertEqual(engine.viewProjection, held)
    }

    private func flick(_ engine: SceneEngine, _ speed: Double) {
        let hub = engine.project(BikeModel.rearAxle)
        func at(_ angle: Double) -> (Double, Double) { (hub.x + cos(angle) * 62, hub.y - sin(angle) * 62) }
        touch(engine, .began, at(0).0, at(0).1)
        for i in 1...20 {
            engine.step(frame, inputs())
            let p = at(speed * frame * Double(i))
            touch(engine, .moved, p.0, p.1)
        }
        touch(engine, .ended, at(speed * frame * 20).0, at(speed * frame * 20).1)
    }

    /// The rear wheel's angle, unwound, read from its matrix as the renderer does.
    private func turn(_ engine: SceneEngine, after last: Double) -> Double {
        let m = engine.partMatrices[Part.rear.rawValue]
        let angle = Double(atan2(m.c0.y, m.c0.x))
        return last + (angle - last).remainder(dividingBy: 2 * .pi)
    }

    func testAFlickedWheelTicks18TimesATurnAndStops() {
        let engine = engine()
        flick(engine, 20)
        engine.step(frame, inputs())
        _ = engine.takeEvents()
        let start = turn(engine, after: 0)
        var angle = start, ticks = 0, seconds = 0.0
        engine.step(frame, inputs())
        ticks += engine.takeEvents().filter { $0 == .spoke }.count
        var next = turn(engine, after: angle)
        XCTAssertEqual((next - angle) / frame, 20, accuracy: 0.5, "it leaves the finger at the finger's speed")
        angle = next
        while !engine.isStill && seconds < 60 {
            engine.step(frame, inputs())
            ticks += engine.takeEvents().filter { $0 == .spoke }.count
            next = turn(engine, after: angle)
            angle = next
            seconds += frame
        }
        XCTAssertEqual(seconds, log(20 / 0.05) / 0.42, accuracy: 0.5)
        XCTAssertEqual(Double(ticks), (angle - start) / (2 * .pi) * 18, accuracy: 1.01)
        XCTAssertGreaterThan(ticks, 100)
        run(engine, 1)
        XCTAssertEqual(turn(engine, after: angle), angle, "stopped is stopped")
    }

    func testAFingerOnTheWheelStopsIt() {
        let engine = engine()
        flick(engine, 20)
        run(engine, 0.5)
        XCTAssertFalse(engine.isStill)
        let hub = engine.project(BikeModel.rearAxle)
        touch(engine, .began, hub.x + 62, hub.y)
        touch(engine, .cancelled, hub.x + 62, hub.y)
        _ = engine.takeEvents()
        run(engine, 0.5)
        XCTAssertTrue(engine.isStill)
        XCTAssertEqual(engine.takeEvents(), [])
    }

    func testALongPauseIsOneShortStep() {
        let a = engine(), b = engine()
        a.go(.power)
        b.go(.power)
        a.step(600, inputs())
        b.step(0.05, inputs())
        XCTAssertEqual(a.viewProjection, b.viewProjection)
        for bad in [Double.nan, .infinity, -1, 0, .greatestFiniteMagnitude] { a.step(bad, inputs(watts: bad, tilt: bad)) }
        XCTAssertTrue(a.project(V3(0, 0, 0)).x.isFinite)
        XCTAssertTrue(a.dynamicLines.allSatisfy { $0.l0.isFinite && $0.width.isFinite && $0.a.0.isFinite })
    }

    // MARK: - The cutting line

    func testTheCuttingLineFollowsTheFinger() throws {
        let engine = engine()
        let y = try XCTUnwrap(engine.cutLineY)
        XCTAssertEqual(y, phone.rulerY(0.76), accuracy: 0.05)
        XCTAssertEqual(touch(engine, .began, 30, y), [])
        var events: [SceneEvent] = []
        for i in 1...20 {
            events += touch(engine, .moved, 30, y + Double(i) * 4)
            engine.step(frame, inputs())
        }
        events += touch(engine, .ended, 30, y + 80)
        let moved = 80 / phone.scale
        XCTAssertEqual(Set(events.map { "\($0)" }), ["cutMoved"])
        XCTAssertEqual(Double(events.count), moved / 0.05, accuracy: 1, "one for every 5 cm")
        run(engine, 1)
        XCTAssertEqual(engine.cut.x, 0.76 - moved, accuracy: 1e-3)
        XCTAssertEqual(engine.place, .bike)
        for _ in 0..<2 {
            touch(engine, .began, 30, try XCTUnwrap(engine.cutLineY))
            touch(engine, .moved, 30, 5000)
            touch(engine, .ended, 30, 5000)
            run(engine, 1)
            XCTAssertEqual(engine.cut.x, -0.36, accuracy: 1e-3, "it stops below the bike")
        }
    }

    func testThereIsNoCuttingLineToHoldWhereItIsNotDrawn() {
        let engine = engine()
        engine.setApart(true)
        XCTAssertNil(engine.cutLineY)
        engine.setApart(false)
        for place in [Place.rides, .wheelie] {
            engine.go(place)
            XCTAssertNil(engine.cutLineY)
        }
        engine.open()
        XCTAssertNil(engine.cutLineY)
    }

    // MARK: - Reduce Motion

    func testReduceMotionJumps() {
        let still = inputs(reduceMotion: true)
        let engine = engine(reduceMotion: true)
        engine.open()
        XCTAssertNil(engine.openingT)
        XCTAssertEqual(engine.scan.y, 99)
        XCTAssertEqual(engine.takeEvents(), [.openingDone])
        for place in Place.allCases where place != .bike {
            let slow = self.engine()
            slow.go(place)
            run(slow, 3)
            engine.go(place)
            XCTAssertTrue(engine.isStill, "\(place)")
            let jumped = engine.project(BikeModel.bottomBracket), settled = slow.project(BikeModel.bottomBracket)
            XCTAssertEqual(jumped.x, settled.x, accuracy: 0.05, "\(place)")
            XCTAssertEqual(jumped.y, settled.y, accuracy: 0.05, "\(place)")
            XCTAssertEqual(engine.dim[Part.frame.rawValue], slow.dim[Part.frame.rawValue], accuracy: 1e-3)
            XCTAssertEqual(engine.cut.x, slow.cut.x, accuracy: 1e-3)
            let before = engine.viewProjection
            engine.step(frame, still)
            XCTAssertEqual(engine.viewProjection, before)
        }
        engine.setApart(true)
        XCTAssertTrue(engine.isStill)
        XCTAssertEqual(engine.partMatrices[Part.hub.rawValue].c3.z, 0.34, accuracy: 1e-6)
    }

    func testReduceMotionTurnedOnLaterEndsWhatIsMoving() {
        let engine = engine()
        engine.open()
        engine.step(frame, inputs(tilt: 1, reduceMotion: true))
        XCTAssertNil(engine.openingT)
        XCTAssertEqual(engine.takeEvents(), [.openingDone])
        XCTAssertTrue(engine.isStill)
        XCTAssertEqual(engine.project(BikeModel.frontAxle).y, phone.rulerY(1.168), accuracy: 0.05, "tilt does not turn it")
    }

    // MARK: - Lines

    func testNoReadingMeansNoLightOnTheWire() {
        let engine = engine()
        func wire(_ watts: Double?) -> [LineInstance] {
            engine.step(frame, inputs(watts: watts))
            return Array(engine.dynamicLines[engine.overStart...])
        }
        XCTAssertEqual(wire(nil).count, 0)
        XCTAssertEqual(wire(0).count, 72)
        XCTAssertEqual(wire(-300).first?.width, wire(0).first?.width, "a charger does not feed the motor")
        XCTAssertGreaterThan(wire(1200).first?.width ?? 0, wire(300).first?.width ?? 0)
        XCTAssertEqual(wire(nil).count, 0)
    }

    func testLinesHaveTheColourOfTheLevelInHand() {
        let engine = engine()
        func colour(_ level: Int, _ preview: Double?) -> SIMD3<Float>? {
            engine.step(frame, inputs(level: level, preview: preview))
            return engine.dynamicLines.last.map { SIMD3($0.color.0, $0.color.1, $0.color.2) }
        }
        XCTAssertEqual(colour(1, nil), SceneEngine.levelColors[1])
        XCTAssertEqual(colour(1, 1.4), SceneEngine.levelColors[1])
        XCTAssertEqual(engine.takeEvents(), [])
        XCTAssertEqual(colour(1, 1.6), SceneEngine.levelColors[2])
        XCTAssertEqual(engine.takeEvents(), [.detent], "the rings click over")
        XCTAssertEqual(colour(1, 1.8), SceneEngine.levelColors[2])
        XCTAssertEqual(colour(9, nil), SceneEngine.levelColors[4])
        XCTAssertEqual(engine.takeEvents(), [])
    }

    func testNeverMoreLinesThanTheBufferHolds() {
        let engine = engine()
        for apart in [false, true] {
            engine.setApart(apart)
            for place in Place.allCases {
                if engine.place != place { engine.go(place) }
                for _ in 0..<90 {
                    engine.step(frame, inputs(level: 4))
                    XCTAssertLessThanOrEqual(engine.dynamicLines.count, 7000)
                    XCTAssertLessThanOrEqual(engine.overStart, engine.dynamicLines.count)
                }
            }
        }
    }

    func testThereIsAPictureBeforeTheFirstStep() {
        let engine = SceneEngine()
        engine.layout = phone
        XCTAssertGreaterThan(engine.dynamicLines.count, 300)
        XCTAssertEqual(engine.partMatrices.count, 17)
        XCTAssertEqual(engine.dim, Array(repeating: 1, count: 17))
        XCTAssertEqual(engine.project(BikeModel.rearAxle).y, phone.rulerY(0), accuracy: 0.05)
        XCTAssertNil(engine.openingT)
        XCTAssertTrue(engine.isStill)
    }

    /// The limit is for a release build; a debug build is several times slower.
    func testAFrameIsCheap() {
        let engine = engine()
        engine.go(.power)
        var worst = 0.0, total = 0.0, lines = 0
        for _ in 0..<600 {
            let start = Date()
            engine.step(1.0 / 120.0, inputs())
            lines += engine.dynamicLines.count
            let took = Date().timeIntervalSince(start)
            total += took
            worst = max(worst, took)
        }
        print(String(format: "SceneEngine.step took %.3f ms, worst %.3f ms, %d lines", total / 600 * 1000, worst * 1000, lines / 600))
        #if !DEBUG
        XCTAssertLessThan(total / 600, 0.0015)
        #endif
    }
}
