import Foundation
import XCTest

/// What the Metal layer is told, checked without a GPU.
final class DrawingTests: XCTestCase {
    // MARK: Memory the shaders read

    /// Shaders.metal has the same numbers in `static_assert`. A struct that grows on one side only would draw rubbish.
    func testUniformsHaveTheShadersLayout() {
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.size, 192)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.stride, 192)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.viewProjection), 0)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.scan), 64)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.cut), 80)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.tint), 96)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.eye), 112)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.screen), 128)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.figureColor), 144)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.figureSurface), 160)
        XCTAssertEqual(MemoryLayout<ShaderUniforms>.offset(of: \.figureRipple), 176)
        XCTAssertEqual(MemoryLayout<Mat4>.stride, 64)
    }

    func testVerticesHaveTheShadersLayout() {
        XCTAssertEqual(MemoryLayout<LineInstance>.stride, 64)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \.b), 12)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \.part), 24)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \.color), 40)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \.l0), 56)
        XCTAssertEqual(MemoryLayout<MeshVertex>.stride, 32)
        XCTAssertEqual(MemoryLayout<MeshVertex>.offset(of: \.normal), 12)
        XCTAssertEqual(MemoryLayout<MeshVertex>.offset(of: \.part), 24)
    }

    func testLinesOverTheBikeKnowNoScanNoCutAndNoTint() {
        let engine = SceneEngine()
        engine.open()
        let bike = ShaderUniforms(engine, pixels: SIMD2(1206, 2622), scale: 3)
        XCTAssertLessThan(bike.scan.y, 0)
        XCTAssertEqual(bike.cut.x, 1)
        XCTAssertEqual(bike.screen, SIMD4(1206, 2622, 3, 0.0003))
        let over = bike.overTheBike
        XCTAssertGreaterThan(over.scan.y, 10)
        XCTAssertEqual(over.cut.x, 0)
        XCTAssertEqual(over.tint, SIMD4(1, 1, 1, 1))
        XCTAssertEqual(over.viewProjection, bike.viewProjection)
        XCTAssertEqual(over.screen, bike.screen)
    }

    // MARK: Frame rate

    private func update(_ pacer: inout FramePacer, visible: Bool = true, paused: Bool = false, still: Bool, flows: Bool = true,
                        dt: Double = 0.01) -> Bool {
        pacer.update(visible: visible, paused: paused, still: still, flows: flows, dt: dt)
    }

    func testDisplayLinkRate() {
        var pacer = FramePacer()
        XCTAssertEqual(pacer.pace, .stopped)
        // Whatever starts, starts fast.
        XCTAssertTrue(update(&pacer, still: true, dt: 0))
        XCTAssertEqual(pacer.pace, .full)
        XCTAssertTrue(update(&pacer, paused: true, still: false))
        XCTAssertEqual(pacer.pace, .stopped)
        XCTAssertFalse(update(&pacer, visible: false, still: false))
        XCTAssertEqual(FramePace.full.rates(DrawLimit(), isTouched: false)?.highest, 120)
        XCTAssertEqual(FramePace.slow.rates(DrawLimit(), isTouched: false)?.highest, 30)
        for pace in [FramePace.idle, .stopped] { XCTAssertNil(pace.rates(DrawLimit(), isTouched: false), "no display link") }
    }

    func testItSlowsDownAfterHalfASecondOfStillnessAndSpeedsUpAtOnce() {
        var pacer = FramePacer()
        func seconds(_ s: Double, still: Bool) {
            for _ in 0..<Int((s * 100).rounded()) { _ = update(&pacer, still: still) }
        }
        seconds(0.45, still: true)
        XCTAssertEqual(pacer.pace, .full)
        // One frame that moves, and the half second starts again.
        seconds(0.01, still: false)
        seconds(0.45, still: true)
        XCTAssertEqual(pacer.pace, .full)
        seconds(0.1, still: true)
        XCTAssertEqual(pacer.pace, .slow)
        // A touch is not a frame: no time goes by with it.
        XCTAssertTrue(update(&pacer, still: false, dt: 0))
        XCTAssertEqual(pacer.pace, .full)
        seconds(0.6, still: true)
        _ = update(&pacer, paused: true, still: true)
        _ = update(&pacer, still: true)
        XCTAssertEqual(pacer.pace, .full, "stillness from before a pause does not count")
        _ = update(&pacer, still: true, dt: 30)
        XCTAssertEqual(pacer.pace, .full, "one late frame is not half a second of stillness")
    }

    /// A hand is never quite still. The view's own loop, for 10 s. Before that 5 s to settle: the phone is
    /// tilted at the start, and the level in the number sloshes for almost 3 s after that.
    private func held(tremble: Double, hertz: Double, shown: Bool) -> (changes: Int, framesPerSecond: Double) {
        let engine = SceneEngine()
        var figure = FigureMotion(), pacer = FramePacer()
        var t = 0.0, changes = 0, frames = 0
        _ = pacer.update(visible: true, paused: false, still: false, flows: true, dt: 0)
        while t < 15 {
            let dt = pacer.pace == .slow ? 1.0 / 30 : pacer.pace == .idle ? FramePace.idleStep : 1.0 / 120
            t += dt
            let tilt = 0.2 + tremble * sin(t * hertz * 2 * .pi)
            engine.step(dt, SceneInputs(watts: 500, level: 2, previewLevel: nil, tiltX: tilt, tiltY: tilt, reduceMotion: false))
            figure.step(dt, visible: shown, tilt: tilt, reduceMotion: false)
            let changed = pacer.update(visible: true, paused: false, still: engine.isStill && figure.isStill,
                                       flows: engine.lightFlows || figure.hasWaves, dt: dt)
            if t > 5 {
                frames += 1
                if changed { changes += 1 }
            }
        }
        return (changes, Double(frames) / 10)
    }

    func testATremblingHandDoesNotKeepTheScreenFast() {
        for shown in [true, false] {
            for hertz in [4.0, 8.0] {
                for tremble in [0.005, 0.023] {
                    let r = held(tremble: tremble, hertz: hertz, shown: shown)
                    let what = "\(tremble) at \(hertz) Hz, number \(shown ? "shown" : "hidden")"
                    XCTAssertEqual(r.changes, 0, what)
                    XCTAssertEqual(r.framesPerSecond, 30, accuracy: 0.5, what)
                }
            }
        }
    }

    func testARealTiltKeepsTheScreenFastWithoutFlapping() {
        let r = held(tremble: 0.5, hertz: 0.7, shown: true)
        XCTAssertEqual(r.changes, 0)
        XCTAssertGreaterThan(r.framesPerSecond, 115)
    }

    func testAHiddenNumberIsStillWhateverTheTilt() {
        var m = FigureMotion()
        for i in 0..<60 { m.step(1.0 / 60, visible: false, tilt: i % 20 < 10 ? 1 : -1, reduceMotion: false) }
        XCTAssertTrue(m.isStill)
        m.step(1.0 / 60, visible: true, tilt: 0, reduceMotion: false)
        XCTAssertFalse(m.isStill)
    }

    // MARK: The battery number

    /// Widths and height of SairaExtraCondensed-SemiBold's figures, in ems.
    private func shape(_ digits: Int) -> FigureShape { FigureShape(digits: digits, digitWidth: 0.4, capHeight: 0.688) }

    func testTwoFiguresAreAsBigAsInTheMockup() {
        let s = shape(2)
        XCTAssertEqual(s.fontSize * 512, 610, accuracy: 1e-9)
        XCTAssertEqual(s.bottom * 512, 470, accuracy: 1e-9)
        XCTAssertEqual(s.middle(of: 0), 0.5 - 0.2 * 610 / 512, accuracy: 1e-9)
        XCTAssertEqual(s.middle(of: 1), 0.5 + 0.2 * 610 / 512, accuracy: 1e-9)
    }

    func testAHundredFitsTheBoxAroundTheSameMiddle() {
        let two = shape(2), three = shape(3)
        XCTAssertGreaterThan(three.middle(of: 0) - 0.2 * three.fontSize, 0)
        XCTAssertLessThan(three.middle(of: 2) + 0.2 * three.fontSize, 1)
        XCTAssertEqual(three.top + three.bottom, two.top + two.bottom, accuracy: 1e-9)
        XCTAssertEqual(shape(1).fontSize, two.fontSize)
    }

    func testTheFigureIsFilledToItsLevel() {
        let s = shape(2)
        XCTAssertEqual(s.surface(percent: 0), s.bottom, accuracy: 1e-9)
        XCTAssertEqual(s.surface(percent: 100), s.top, accuracy: 1e-9)
        XCTAssertEqual(s.surface(percent: 50), (s.top + s.bottom) / 2, accuracy: 1e-9)
        XCTAssertEqual(s.surface(percent: 130), s.top, accuracy: 1e-9)
        XCTAssertEqual(s.surface(percent: -4), s.bottom, accuracy: 1e-9)
    }

    /// A full battery has no dry corner, an empty one no wet one.
    func testNoWavesWhenFullOrEmpty() {
        XCTAssertEqual(FigureShape.ripple(percent: 100), 0)
        XCTAssertEqual(FigureShape.ripple(percent: 0), 0)
        XCTAssertEqual(FigureShape.ripple(percent: 96), 1)
        XCTAssertEqual(FigureShape.ripple(percent: 50), 1)
        XCTAssertLessThan(FigureShape.ripple(percent: 99), 0.5)
    }

    func testTheFigureShowsAtOnceTheFirstTimeAndFadesAfterThat() {
        var m = FigureMotion()
        m.step(1.0 / 60, visible: true, tilt: 0, reduceMotion: false)
        XCTAssertEqual(m.alpha, 1)
        XCTAssertTrue(m.isStill)
        m.step(1.0 / 60, visible: false, tilt: 0, reduceMotion: false)
        XCTAssertEqual(m.alpha, 0.91, accuracy: 0.001)
        XCTAssertFalse(m.isStill)
        for _ in 0..<60 { m.step(1.0 / 60, visible: false, tilt: 0, reduceMotion: false) }
        XCTAssertEqual(m.alpha, 0)
        XCTAssertTrue(m.isStill)
    }

    func testTheFadeTakesTheSameTimeAtAnyFrameRate() {
        var slow = FigureMotion(), fast = FigureMotion()
        slow.step(1.0 / 30, visible: false, tilt: 0, reduceMotion: false)
        fast.step(1.0 / 30, visible: false, tilt: 0, reduceMotion: false)
        for _ in 0..<6 { slow.step(1.0 / 30, visible: true, tilt: 0, reduceMotion: false) }
        for _ in 0..<24 { fast.step(1.0 / 120, visible: true, tilt: 0, reduceMotion: false) }
        XCTAssertEqual(slow.alpha, fast.alpha, accuracy: 1e-9)
    }

    func testTheLevelSloshesAndCalmsDown() {
        var m = FigureMotion()
        for _ in 0..<20 { m.step(1.0 / 60, visible: true, tilt: 0.3, reduceMotion: false) }
        XCTAssertGreaterThan(m.lean, 0.05)
        XCTAssertFalse(m.isStill)
        for _ in 0..<400 { m.step(1.0 / 60, visible: true, tilt: 0, reduceMotion: false) }
        XCTAssertEqual(m.lean, 0, accuracy: 0.01)
        XCTAssertTrue(m.isStill)
        for i in 0..<600 {
            m.step(1.0 / 60, visible: true, tilt: i % 60 < 30 ? 1000 : -.infinity, reduceMotion: false)
            XCTAssertLessThanOrEqual(abs(m.lean), 1)
        }
    }

    func testReduceMotionStopsTheWaves() {
        var m = FigureMotion()
        for _ in 0..<10 { m.step(1.0 / 60, visible: true, tilt: 3, reduceMotion: true) }
        XCTAssertEqual(m.lean, 0)
        XCTAssertEqual(m.phases, SIMD2(0, 0))
        m.step(1.0 / 60, visible: false, tilt: 3, reduceMotion: true)
        XCTAssertEqual(m.alpha, 0)
    }

    func testWavesStayExactAfterHours() {
        var m = FigureMotion()
        for _ in 0..<20_000 { m.step(0.05, visible: true, tilt: 0, reduceMotion: false) }
        XCTAssertLessThan(abs(m.phases.x), 7)
        XCTAssertLessThan(abs(m.phases.y), 7)
    }

    func testTheNumberStandsBehindTheWholeBikeOnly() {
        let engine = SceneEngine()
        XCTAssertTrue(engine.showsFigure)
        engine.open()
        XCTAssertFalse(engine.showsFigure)
        engine.skipOpening()
        XCTAssertTrue(engine.showsFigure)
        engine.setApart(true)
        XCTAssertFalse(engine.showsFigure)
        engine.setApart(false)
        engine.go(.power)
        XCTAssertFalse(engine.showsFigure)
    }

    func testTheNumberHasTheColorOfTheLevelInHand() {
        func color(_ level: Int, _ preview: Double?) -> SIMD3<Float> {
            SceneInputs(watts: nil, level: level, previewLevel: preview, tiltX: 0, tiltY: 0, reduceMotion: false).levelColor
        }
        XCTAssertEqual(color(2, nil), SceneEngine.levelColors[2])
        XCTAssertEqual(color(2, 3.4), SceneEngine.levelColors[3])
        XCTAssertEqual(color(2, .nan), SceneEngine.levelColors[2])
        XCTAssertEqual(color(9, nil), SceneEngine.levelColors[4])
        XCTAssertEqual(color(-1, nil), SceneEngine.levelColors[0])
    }
}
