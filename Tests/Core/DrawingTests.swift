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

    func testDisplayLinkRate() {
        XCTAssertEqual(FramePace.choose(visible: true, paused: false, still: false), .full)
        XCTAssertEqual(FramePace.choose(visible: true, paused: false, still: true), .slow)
        XCTAssertEqual(FramePace.choose(visible: true, paused: true, still: false), .stopped)
        XCTAssertEqual(FramePace.choose(visible: false, paused: false, still: false), .stopped)
        XCTAssertEqual(FramePace.full.preferred, 120)
        XCTAssertEqual(FramePace.slow.preferred, 30)
        XCTAssertLessThanOrEqual(FramePace.slow.highest, 30)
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
