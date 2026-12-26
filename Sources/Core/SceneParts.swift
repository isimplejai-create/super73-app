import Foundation

/// Where each part of the bike is, how it comes off, and how bright it is (app.js, `mats`; dirs.js, `Blade.out`).
struct SceneParts {
    /// In the order of `Part`, then one that never moves.
    private(set) var matrices = [Mat4](repeating: .identity, count: 17)
    private(set) var dim = [Float](repeating: 1, count: 17)

    /// How far each part has come off, 0 to 1. Heavy parts have softer springs.
    private var off: [Spring] = [(120, 17), (150, 18), (95, 15), (170, 20), (200, 22), (140, 18), (210, 22), (180, 20),
                                 (80, 14), (80, 14), (110, 16), (130, 17), (160, 19), (120, 17), (190, 21), (175, 20)]
        .map { Spring(0, $0.0, $0.1) }
    private var bright = [Float](repeating: 1, count: 16)

    /// `apart` is 0 for the whole bike to 1 for all the way apart.
    mutating func aim(apart: Double, place: Place) {
        for i in off.indices {
            off[i].t = Self.reach(i, apart)
            bright[i] = Self.brightness(of: i, in: place)
        }
    }

    mutating func step(_ dt: Double) {
        let part = Float(min(1, dt * 7))
        for i in off.indices {
            off[i].step(dt)
            dim[i] += (bright[i] - dim[i]) * part
        }
    }

    mutating func jump() {
        for i in off.indices {
            off[i].set(off[i].t)
            dim[i] = bright[i]
        }
    }

    /// Puts the bike together at once.
    mutating func assemble() {
        for i in off.indices { off[i].set(0) }
    }

    /// Asks where things should be instead of where they were last told to go, so it is right before the next step.
    func isStill(apart: Double, place: Place) -> Bool {
        for i in off.indices {
            let gap = off[i].v - Self.reach(i, apart), change = dim[i] - Self.brightness(of: i, in: place)
            // 0.003 of the longest way is 1 mm, a quarter of a point.
            if abs(gap) > 3e-3 || abs(off[i].s) > 3e-2 || abs(change) > 0.01 { return false }
        }
        return true
    }

    func offset(_ part: Part) -> V3 { Self.out[part.rawValue] * off[part.rawValue].v }

    /// Works out the matrices. The hub turns with the rear wheel, its planet gears slower.
    mutating func place(wheel: Double) {
        for part in Part.allCases {
            let angle: Double, pivot = BikeModel.rearAxle
            switch part {
            case .rear, .hub: angle = wheel
            case .planet: angle = wheel * 0.4
            default: angle = 0
            }
            let c = cos(angle), s = sin(angle), away = offset(part)
            let x: Double = pivot.x - c * pivot.x + s * pivot.y + away.x
            let y: Double = pivot.y - s * pivot.x - c * pivot.y + away.y
            matrices[part.rawValue] = Mat4(c0: SIMD4(Float(c), Float(s), 0, 0), c1: SIMD4(Float(-s), Float(c), 0, 0),
                                           c2: SIMD4(0, 0, 1, 0), c3: SIMD4(Float(x), Float(y), Float(away.z), 1))
        }
    }

    // MARK: - The mockup's numbers

    /// Every part has its own share of the way: they leave in their order, and all are fully off at 1.
    private static let delay = 0.16
    private static func reach(_ i: Int, _ apart: Double) -> Double {
        (apart * (1 + delay * 5) - delay * order[i]).clamped(0, 1)
    }

    /// A part's turn to leave, 0 to 5, by `Part`.
    private static let order: [Double] = [2, 1, 2, 4, 5, 0, 1, 2, 3, 0, 1, 1, 3, 4, 2, 0]
    /// How far each part goes.
    static let out: [V3] = Part.allCases.map { part in
        switch part {
        case .frame: return V3(0, 0, 0)
        case .shell: return V3(0.05, 0.10, 0.26)
        case .cells: return V3(0.05, 0.10, -0.02)
        case .lid: return V3(0, -0.06, 0.30)
        case .board: return V3(0, -0.06, 0.06)
        case .hub: return V3(-0.02, 0, 0.34)
        case .stator: return V3(-0.02, 0, 0.12)
        case .planet: return V3(-0.02, 0, 0.23)
        case .rear: return V3(-0.30, 0, -0.06)
        case .front: return V3(0.34, -0.02, 0)
        case .fork: return V3(0.16, 0.02, 0)
        case .bars: return V3(0.18, 0.12, 0)
        case .seat: return V3(-0.08, 0.16, 0)
        case .swing: return V3(-0.10, -0.02, -0.02)
        case .crank: return V3(0, -0.14, 0.16)
        case .lamp: return V3(0.30, 0.14, 0)
        }
    }

    /// The parts a place is about stay bright.
    private static func brightness(of part: Int, in p: Place) -> Float {
        let bright: ClosedRange<Int>
        switch p {
        case .bike, .wheelie: return 1
        case .battery: bright = Part.shell.rawValue...Part.cells.rawValue
        case .controller: bright = Part.lid.rawValue...Part.board.rawValue
        case .power: bright = Part.hub.rawValue...Part.planet.rawValue
        case .rides: bright = Part.front.rawValue...Part.front.rawValue
        }
        return bright.contains(part) ? 1 : 0.11
    }
}

// MARK: - What each place is about (dirs.js, app.js)

extension Place {
    /// The part it shows, and the point of that part that a tap has to be near. The whole bike has none.
    var target: (part: Part, point: V3)? {
        switch self {
        case .bike: return nil
        case .battery: return (.shell, V3(0.67, 0.79, 0))
        case .controller: return (.lid, V3(0.57, 0.525, 0))
        case .power: return (.hub, BikeModel.rearAxle)
        case .rides: return (.front, BikeModel.frontAxle)
        case .wheelie: return (.bars, V3(0.85, 1.06, 0))
        }
    }

    /// Where the cutting line waits. -1 is off the bike.
    var cutStop: Double {
        switch self {
        case .bike: return 0.76
        case .battery: return 1
        case .controller: return 0.66
        case .power: return 0.16
        case .rides, .wheelie: return -1
        }
    }
}
