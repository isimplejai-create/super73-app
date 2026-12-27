import Foundation

/// The battery percentage as the big number that stands behind the bike, filled to its own level (dirs.js, `tex`).
struct BatteryFigure {
    /// Nil when the bike has not said: then there is no number.
    var percent: Int?
    var color: SIMD3<Float>
    /// How the level leans, -1 to 1.
    var slosh: Float
    /// How much of it shows, 0 to 1.
    var opacity: Float = 1
    /// Where the two waves on the level are, in radians.
    var phases = SIMD2<Float>(0, 0)
}

/// Where the figures stand in their square texture. Everything is a share of the square, 0 to 1 from the top left.
/// The mockup's square had 512 dots: figures of 610, standing on 470.
struct FigureShape: Equatable {
    let digits: Int
    let fontSize, top, bottom: Double
    private let step: Double

    /// `digitWidth` and `capHeight` are the font's, for a size of 1.
    init(digits: Int, digitWidth: Double, capHeight: Double) {
        self.digits = max(1, digits)
        let full = 610.0 / 512, line = 470.0 / 512
        // The mockup never had 100, which is wider than the square at that size.
        fontSize = min(full, 0.97 / (Double(self.digits) * digitWidth))
        let middle = line - full * capHeight / 2
        top = middle - fontSize * capHeight / 2
        bottom = middle + fontSize * capHeight / 2
        step = digitWidth * fontSize
    }

    /// Every figure has the same room, so 96 and 91 stand in the same place.
    func middle(of i: Int) -> Double {
        0.5 + (Double(i) - Double(digits - 1) / 2) * step
    }

    /// Height of the level: 0 % is where the figures stand, 100 % their top.
    func surface(percent: Int) -> Double {
        bottom.mixed(top, Double(min(100, max(0, percent))) / 100)
    }

    /// How high the waves are, 0 to 1. None when full or empty, so a full battery has no dry corner.
    static func ripple(percent: Int) -> Double {
        (Double(min(percent, 100 - percent)) / 4).clamped(0, 1)
    }
}

/// How the number comes and goes, and how its level sloshes when the phone is tilted (dirs.js, `step` and `tex`).
struct FigureMotion {
    private(set) var alpha = 0.0
    private(set) var phases = SIMD2<Double>(0, 0)
    /// The same spring as the engine's, for how fast the tilt changes.
    private var tilt = Spring(0, 60, 13)
    private var wave = Spring(0, 26, 2.2)
    private var isNew = true
    private var aim = 0.0
    private var waves = true

    var lean: Double { wave.v.clamped(-1, 1) }
    /// Its waves never stop, but they are slow. The tilt has the engine's limits, which a hand holding the phone stays
    /// under. A number that does not show cannot be seen to move.
    var isStill: Bool {
        guard alpha == aim else { return false }
        return aim == 0 || (abs(tilt.v - tilt.t) < 0.03 && abs(tilt.s) < 0.1 && abs(wave.v) < 0.03 && abs(wave.s) < 0.15)
    }

    /// Its waves can be seen to move.
    var hasWaves: Bool { waves && alpha > 0 }

    /// `flows` is false on a phone that is too hot: then the waves stand still.
    mutating func step(_ dt: Double, visible: Bool, tilt x: Double, reduceMotion: Bool, flows: Bool = true) {
        aim = visible ? 1 : 0
        waves = flows && !reduceMotion
        if isNew || reduceMotion {
            alpha = aim
        } else {
            // The mockup went 9 % of the way in each of its 60 frames a second.
            alpha += (aim - alpha) * (1 - pow(0.91, dt * 60))
            if abs(aim - alpha) < 0.01 { alpha = aim }
        }
        isNew = false
        guard !reduceMotion else {
            tilt.set(0)
            wave.set(0)
            phases = SIMD2(0, 0)
            return
        }
        tilt.t = x.isFinite ? x.clamped(-1.4, 1.4) : 0
        tilt.step(dt)
        wave.s += tilt.s * dt * 10
        wave.step(dt)
        guard flows else { return }
        // Wrapped, because a shader's sine of a big number is coarse.
        phases = SIMD2((phases.x + dt * 1.7).truncatingRemainder(dividingBy: 2 * .pi),
                       (phases.y + dt * 2.3).truncatingRemainder(dividingBy: 2 * .pi))
    }
}

extension BatteryFigure {
    init(percent: Int?, color: SIMD3<Float>, motion: FigureMotion) {
        self.init(percent: percent, color: color, slosh: Float(motion.lean), opacity: Float(motion.alpha),
                  phases: SIMD2(Float(motion.phases.x), Float(motion.phases.y)))
    }
}

extension SceneInputs {
    /// The colour of the level in hand, or else of the bike's.
    var levelColor: SIMD3<Float> {
        let hand = previewLevel.flatMap { $0.isFinite ? $0 : nil }
        return SceneEngine.levelColors[Int((hand ?? Double(level)).clamped(0, 4).rounded())]
    }
}

extension SceneEngine {
    /// The number stands behind the whole bike, and nowhere else.
    var showsFigure: Bool { place == .bike && !isApart && openingT == nil }
}
