import Foundation

/// The lines that are made again for every frame: outlines of round parts, light on the wire, the motor's rings
/// (app.js, `outlines`, `wire`, `motorRings`, and `put` in engine.js).
struct SceneLines {
    /// What the renderer's buffer holds. More are dropped, as in the mockup.
    static let limit = 7000

    /// The outlines first, hidden by what is in front of them, then the lines that are drawn over everything.
    private(set) var lines: [LineInstance] = []
    private(set) var overStart = 0

    /// A sweep with everything worked out that does not depend on where you look from.
    private struct Tube {
        /// A closed tube has its first point again at the end.
        var points: [(at: V3, along: V3, radius: Double)]
        var part: Int
        var width, light, kind: Float
    }

    private let tubes: [Tube]
    private let wire: [V3]

    init(_ model: BikeModel) {
        wire = model.wire
        // A tube without light has no outlines (the rims' inner edge).
        tubes = model.sweeps.filter { $0.light != 0 }.map { sweep in
            let p = sweep.points, n = p.count
            let points = (0...(sweep.closed ? n : n - 1)).map { i -> (at: V3, along: V3, radius: Double) in
                let q = i % n
                let before = sweep.closed ? (q - 1 + n) % n : max(0, q - 1)
                let after = sweep.closed ? (q + 1) % n : min(n - 1, q + 1)
                return (at: p[q], along: p[after] - p[before], radius: sweep.radius(Double(q) / Double(n - 1)))
            }
            return Tube(points: points, part: sweep.part.rawValue, width: Float(sweep.width),
                        light: Float(sweep.light), kind: Float(sweep.kind))
        }
        lines.reserveCapacity(Self.limit)
    }

    /// Starts a new frame with the two edges of every tube as seen from `eye`.
    mutating func outline(eye: V3, parts: [Mat4]) {
        lines.removeAll(keepingCapacity: true)
        for tube in tubes {
            // The eye as this part sees it: parts only turn about z, so the way back is a turn the other way.
            let m = parts[tube.part]
            let c = Double(m.c0.x), s = Double(m.c0.y)
            let ex = eye.x - Double(m.c3.x), ey = eye.y - Double(m.c3.y)
            let from = V3(c * ex + s * ey, -s * ex + c * ey, eye.z - Double(m.c3.z))
            var lastA = V3(0, 0, 0), lastB = V3(0, 0, 0)
            for i in tube.points.indices {
                let p = tube.points[i]
                let side = p.along.cross(from - p.at)
                let length = side.length
                let out: V3 = side * (p.radius / (length == 0 ? 1 : length))
                let a: V3 = p.at + out, b: V3 = p.at - out
                if i > 0 {
                    put(lastA, a, part: tube.part, width: tube.width, light: tube.light, kind: tube.kind, SIMD3(1, 1, 1))
                    put(lastB, b, part: tube.part, width: tube.width, light: tube.light, kind: tube.kind, SIMD3(1, 1, 1))
                }
                lastA = a
                lastB = b
            }
        }
        overStart = lines.count
    }

    /// Three pulses of light on their way from the battery to the motor. `flow` is how far they have come, 0 to 1.
    mutating func light(watts: Double, flow: Double, color: SIMD3<Float>) {
        let n = wire.count - 1
        let load = (watts / 2400).clamped(0, 1)
        func brightness(_ i: Int) -> Float {
            var at = (Double(i) / Double(n) * 3 - flow).truncatingRemainder(dividingBy: 1)
            if at < 0 { at += 1 }
            let pulse = exp(-(at - 0.5) * (at - 0.5) * (70 - 40 * load))
            return Float(0.10 + 0.25 * load + (0.25 + 1.5 * load) * pulse)
        }
        let width = Float(1.2 + load * 1.6)
        var before = brightness(0)
        for i in 0..<n {
            let after = brightness(i + 1)
            put(wire[i], wire[i + 1], part: Self.fixed, width: width, light: 1, kind: 2, color, 1, before, after)
            before = after
        }
    }

    /// The motor's lens rings around `middle`, each turned to its own angle.
    mutating func rings(_ angles: (Double, Double, Double), around middle: V3, color: SIMD3<Float>, alpha: Double) {
        ring(middle, 0.128, marks: 24, part: 0.30, angles.0, markLength: 0.007, markWidth: 0.8, color, alpha)
        ring(middle, 0.152, marks: 60, part: 0.62, angles.1, markLength: 0.007, markWidth: 0.8, color, alpha)
        ring(middle, 0.176, marks: 5, part: 0.86, angles.2, markLength: 0.017, markWidth: 2, color, alpha)
    }

    /// An open ring: `part` of the way round, with marks on its inner side.
    private mutating func ring(_ middle: V3, _ r: Double, marks: Int, part: Double, _ angle: Double,
                               markLength: Double, markWidth: Float, _ color: SIMD3<Float>, _ alpha: Double) {
        let turn = Double.pi * 2
        func at(_ a: Double, _ r: Double, _ z: Double) -> V3 {
            V3(middle.x + cos(a) * r, middle.y + sin(a) * r, middle.z + z)
        }
        for z in Self.ringSides {
            var last = at(angle, r, z)
            for j in 1...64 {
                let next = at(angle + Double(j) / 64 * turn * part, r, z)
                put(last, next, part: Self.fixed, width: 1.1, light: 1, kind: 2, color, Float(alpha * (z < 0 ? 0.45 : 1)))
                last = next
            }
        }
        var j = 0
        while Double(j) < Double(marks) * part {
            let a = angle + Double(j) / Double(marks) * turn
            put(at(a, r, 0.02), at(a, r - markLength, 0.02), part: Self.fixed, width: markWidth, light: 1, kind: 2,
                color, Float(alpha))
            j += 1
        }
    }

    private static let ringSides = [-0.02, 0.02]
    /// The 17th matrix, after the 16 parts, never moves.
    private static let fixed = 16

    private mutating func put(_ a: V3, _ b: V3, part: Int, width: Float, light: Float, kind: Float,
                              _ color: SIMD3<Float>, _ alpha: Float = 1, _ l0: Float = 1, _ l1: Float = 1) {
        guard lines.count < Self.limit else { return }
        lines.append(LineInstance(a: (Float(a.x), Float(a.y), Float(a.z)), b: (Float(b.x), Float(b.y), Float(b.z)),
                                  part: Float(part), width: width, light: light, kind: kind,
                                  color: (color.x, color.y, color.z, alpha), l0: l0, l1: l1))
    }
}
