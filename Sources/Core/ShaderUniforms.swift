import Foundation

/// The numbers all shaders share. `ShaderUniforms` in Shaders.metal is the same struct, and a test checks the layout.
/// Only groups of four: a group of three has another size in Metal than in memory.
struct ShaderUniforms {
    var viewProjection: Mat4
    /// Axis, position, direction, how fast the glow falls off.
    var scan: SIMD4<Float>
    /// Above 0 when something is cut away, then x and z of the cut.
    var cut: SIMD4<Float>
    /// Multiplies the colour of the lines.
    var tint: SIMD4<Float>
    var eye: SIMD4<Float>
    /// Width and height in pixels, pixels per point, and how far lines are pulled in front of the skin they lie on.
    var screen: SIMD4<Float>

    /// The battery number: colour of the level, then how much of the number shows, 0 to 1.
    var figureColor = SIMD4<Float>(0, 0, 0, 0)
    /// Height of the level from the top of the square, how it leans, how high its waves are.
    var figureSurface = SIMD4<Float>(0, 0, 0, 0)
    /// Where its two waves are, in radians.
    var figureRipple = SIMD4<Float>(0, 0, 0, 0)

    init(_ engine: SceneEngine, pixels: SIMD2<Float>, scale: Float) {
        viewProjection = engine.viewProjection
        scan = engine.scan
        let c = engine.cut
        cut = SIMD4(c.on ? 1 : 0, Float(c.x), Float(c.z), 0)
        tint = SIMD4(0.93, 0.955, 0.97, 1)
        eye = SIMD4(Float(engine.eye.x), Float(engine.eye.y), Float(engine.eye.z), 1)
        // Half the mockup's 0.0006: its depth ran from -1 to 1, Metal's from 0 to 1.
        screen = SIMD4(pixels.x, pixels.y, scale, 0.0003)
    }

    /// For the lines from `overStart` on: they have their own colours, and nothing hides them.
    var overTheBike: ShaderUniforms {
        var u = self
        u.scan = SIMD4(0, 99, 1, 60)
        u.cut = SIMD4(0, 0, 0, 0)
        u.tint = SIMD4(1, 1, 1, 1)
        return u
    }

    mutating func show(_ figure: BatteryFigure, _ shape: FigureShape) {
        let percent = figure.percent ?? 0
        figureColor = SIMD4(figure.color.x, figure.color.y, figure.color.z, figure.opacity)
        figureSurface = SIMD4(Float(shape.surface(percent: percent)), figure.slosh,
                              Float(FigureShape.ripple(percent: percent)), 0)
        figureRipple = SIMD4(figure.phases.x, figure.phases.y, 0, 0)
    }
}
