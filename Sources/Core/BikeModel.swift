import Foundation

// The bike, ported one to one from the approved mockup (reference/blade/engine.js, `build`).
// The order of lines, triangles and sweeps is the mockup's too: the tests compare them one by one.

/// What moves together. The number is the index of the part's matrix in the shaders.
enum Part: Int, CaseIterable {
    case frame, shell, cells, lid, board, hub, stator, planet, rear, front, fork, bars, seat, swing, crank, lamp
}

/// One line segment as the vertex buffer holds it: 16 floats. The declaration order is the memory order.
struct LineInstance {
    var a: (Float, Float, Float)
    var b: (Float, Float, Float)
    var part, width, light: Float
    /// 0 skin, 1 inside, 2 wire.
    var kind: Float
    /// Red, green, blue, alpha. A tuple because SIMD4 would be moved to byte 48 by its alignment.
    var color: (Float, Float, Float, Float)
    /// Brightness at end a and at end b.
    var l0, l1: Float
}

/// One corner of a solid triangle: 8 floats.
struct MeshVertex {
    var position: (Float, Float, Float)
    var normal: (Float, Float, Float)
    var part, kind: Float
}

/// A tube's centre line. Its two outlines depend on where you look from, so they are made each frame.
struct Sweep {
    var points: [V3]
    /// Radius at 0 (first point) to 1 (last point).
    var radius: (Double) -> Double
    var part: Part
    var width, light: Double
    var kind: Int
    var closed: Bool
}

struct BikeModel {
    /// The lines that never change.
    let lines: [LineInstance]
    /// Three corners per triangle.
    let triangles: [MeshVertex]
    let sweeps: [Sweep]
    /// The power wire: battery, controller, motor.
    let wire: [V3]

    static let shared = BikeModel()
    static let rearAxle = V3(0, 0.318, 0)
    static let frontAxle = V3(1.168, 0.308, 0)
    static let bottomBracket = V3(0.47, 0.315, 0)

    init() {
        var builder = Builder()
        builder.wheels()
        builder.motor()
        builder.frame()
        builder.swingarm()
        builder.battery()
        builder.controller()
        builder.seat()
        builder.front()
        builder.lampAndFenders()
        builder.cranks()
        lines = builder.lines
        triangles = builder.triangles
        sweeps = builder.sweeps
        wire = Self.powerWire()
    }

    /// A smooth curve through the points the wire is clipped to (Catmull-Rom, 8 steps between each two).
    private static func powerWire() -> [V3] {
        let k: [V3] = [V3(0.66, 0.76, 0), V3(0.60, 0.70, 0.03), V3(0.575, 0.60, 0.02), V3(0.572, 0.52, 0.004),
                       V3(0.53, 0.455, 0.03), V3(0.44, 0.40, 0.055), V3(0.30, 0.392, 0.108),
                       V3(0.12, 0.352, 0.112), V3(0.03, 0.33, 0.10), V3(0, 0.318, 0.04)]
        var out: [V3] = []
        for i in 0..<(k.count - 1) {
            let a = k[max(0, i - 1)], b = k[i], c = k[i + 1], d = k[min(k.count - 1, i + 2)]
            let linear: V3 = c - a
            var square: V3 = 2 * a - 5 * b
            square += 4 * c - d
            var cube: V3 = 3 * b - a
            cube += d - 3 * c
            for j in 0..<8 {
                let t = Double(j) / 8, t2 = t * t, t3 = t2 * t
                var p: V3 = 2 * b + linear * t
                p += square * t2
                p += cube * t3
                out.append(0.5 * p)
            }
        }
        out.append(k[k.count - 1])
        return out
    }
}

private let tau = Double.pi * 2

/// A point of a circle that faces the side of the bike.
private func ring(_ c: V3, _ r: Double, _ angle: Double) -> V3 {
    V3(c.x + cos(angle) * r, c.y + sin(angle) * r, c.z)
}

/// `n` points all the way round, or `n + 1` from one end of an arc to the other.
private func circle(_ c: V3, _ r: Double, _ n: Int, _ a0: Double = 0, _ a1: Double = tau) -> [V3] {
    let full = abs(a1 - a0 - tau) < 1e-6
    return (0..<(full ? n : n + 1)).map { ring(c, r, a0 + (a1 - a0) * Double($0) / Double(n)) }
}

/// Teeth: two points out, two points in, all the way round.
private func gear(_ c: V3, _ n: Int, _ outer: Double, _ inner: Double) -> [V3] {
    (0..<n).map { ring(c, $0 % 4 < 2 ? outer : inner, Double($0) / Double(n) * tau) }
}

/// A corner of a block's outline, with its own rounding if the block's is not right for it.
private struct Corner {
    var x, y: Double
    var radius: Double?

    init(_ x: Double, _ y: Double, _ radius: Double? = nil) {
        self.x = x
        self.y = y
        self.radius = radius
    }
}

/// Unit direction in the side plane from one point to another.
private func toward(_ x: Double, _ y: Double) -> V3 {
    V3(x, y, 0).normalized
}

private func roundedOutline(_ poly: [Corner], _ radius: Double, _ n: Int = 4) -> [SIMD2<Double>] {
    var out: [SIMD2<Double>] = []
    for (i, q) in poly.enumerated() {
        let a = poly[(i - 1 + poly.count) % poly.count], b = poly[(i + 1) % poly.count]
        let toA = toward(a.x - q.x, a.y - q.y), toB = toward(b.x - q.x, b.y - q.y)
        let sideA = hypot(a.x - q.x, a.y - q.y) * 0.45, sideB = hypot(b.x - q.x, b.y - q.y) * 0.45
        let r = min(q.radius ?? radius, sideA, sideB)
        for j in 0...n {
            let t = Double(j) / Double(n), s = 1 - t
            let x: Double = q.x + toA.x * r * s * s + toB.x * r * t * t
            let y: Double = q.y + toA.y * r * s * s + toB.y * r * t * t
            out.append(SIMD2(x, y))
        }
    }
    return out
}

private func corner(_ position: V3, _ normal: V3, _ part: Part, _ kind: Int) -> MeshVertex {
    MeshVertex(position: (Float(position.x), Float(position.y), Float(position.z)),
               normal: (Float(normal.x), Float(normal.y), Float(normal.z)),
               part: Float(part.rawValue), kind: Float(kind))
}

private struct Builder {
    var lines: [LineInstance] = []
    var triangles: [MeshVertex] = []
    var sweeps: [Sweep] = []

    init() {
        lines.reserveCapacity(5344)
        triangles.reserveCapacity(6600 * 3)
        sweeps.reserveCapacity(40)
    }

    // MARK: - Pieces

    mutating func seg(_ a: V3, _ b: V3, _ part: Part, _ width: Double = 0.8, _ light: Double = 0.8, _ kind: Int = 0) {
        lines.append(LineInstance(a: (Float(a.x), Float(a.y), Float(a.z)), b: (Float(b.x), Float(b.y), Float(b.z)),
                                  part: Float(part.rawValue), width: Float(width), light: Float(light),
                                  kind: Float(kind), color: (1, 1, 1, 1), l0: 1, l1: 1))
    }

    mutating func path(_ points: [V3], _ part: Part, _ width: Double, _ light: Double, _ kind: Int = 0,
                       closed: Bool = false) {
        for i in 0..<(points.count - (closed ? 0 : 1)) {
            seg(points[i], points[(i + 1) % points.count], part, width, light, kind)
        }
    }

    mutating func triangle(_ a: MeshVertex, _ b: MeshVertex, _ c: MeshVertex) {
        triangles.append(a)
        triangles.append(b)
        triangles.append(c)
    }

    mutating func sweepMesh(_ points: [V3], _ radius: (Double) -> Double, _ closed: Bool, _ part: Part,
                            _ kind: Int, _ sides: Int) {
        let n = points.count
        var rings: [[(at: V3, out: V3)]] = []
        rings.reserveCapacity(n)
        for i in 0..<n {
            let a = points[closed ? (i - 1 + n) % n : max(0, i - 1)]
            let b = points[closed ? (i + 1) % n : min(n - 1, i + 1)]
            let t: V3 = (b - a).normalized
            var u: V3 = abs(t.z) > 0.9 ? V3(1, 0, 0) : V3(0, 0, 1)
            let s = t.cross(u).normalized
            u = s.cross(t).normalized
            let r = radius(Double(i) / Double(n - 1))
            rings.append((0..<sides).map { j in
                let q = Double(j) / Double(sides) * tau
                let d: V3 = s * cos(q) + u * sin(q)
                return (at: points[i] + d * r, out: d)
            })
        }
        for i in 0..<(n - (closed ? 0 : 1)) {
            for j in 0..<sides {
                let a = rings[i][j], b = rings[(i + 1) % n][j]
                let c = rings[(i + 1) % n][(j + 1) % sides], d = rings[i][(j + 1) % sides]
                let va = corner(a.at, a.out, part, kind), vc = corner(c.at, c.out, part, kind)
                triangle(va, corner(b.at, b.out, part, kind), vc)
                triangle(va, vc, corner(d.at, d.out, part, kind))
            }
        }
        guard !closed else { return }
        for (i, sign) in [(0, -1.0), (n - 1, 1.0)] {
            let t: V3 = (points[n - 1] - points[0]).normalized * sign
            let centre = corner(points[i], t, part, kind)
            for j in 0..<sides {
                triangle(centre, corner(rings[i][j].at, t, part, kind),
                         corner(rings[i][(j + 1) % sides].at, t, part, kind))
            }
        }
    }

    /// A round bar: a solid, a circle on each open end, and a sweep for its outlines.
    mutating func tube(_ points: [V3], _ r: Double, _ part: Part, w: Double = 1.1, l: Double = 1, k: Int = 0,
                       closed: Bool = false, sides: Int = 10) {
        let radius: (Double) -> Double = { _ in r }
        sweepMesh(points, radius, closed, part, k, sides)
        sweeps.append(Sweep(points: points, radius: radius, part: part, width: w, light: l, kind: k, closed: closed))
        guard !closed else { return }
        let last = points.count - 1
        for i in [0, last] {
            let t: V3 = (points[min(i + 1, last)] - points[max(0, i - 1)]).normalized
            let u: V3 = abs(t.z) > 0.9 ? V3(1, 0, 0) : V3(0, 0, 1)
            let s = t.cross(u).normalized
            let v = s.cross(t)
            let end: [V3] = (0..<14).map { j in
                let q = Double(j) / 14 * tau
                let offset: V3 = s * (cos(q) * r) + v * (sin(q) * r)
                return points[i] + offset
            }
            path(end, part, w * 0.7, l * 0.7, k, closed: true)
        }
    }

    /// A short thick tube lying across the bike.
    mutating func disc(_ c: V3, _ r: Double, _ halfWidth: Double, _ part: Part, w: Double = 1.1, sides: Int = 36) {
        tube([V3(c.x, c.y, c.z - halfWidth), V3(c.x, c.y, c.z + halfWidth)], r, part, w: w, sides: sides)
    }

    /// A side profile pushed out to width `2h`, with bevelled edges.
    mutating func block(_ poly: [Corner], _ h: Double, _ bevel: Double, _ part: Part, r: Double = 0.012,
                        w: Double = 1, l: Double = 0.95, z: Double = 0) {
        let q = roundedOutline(poly, r), n = q.count
        var centre = SIMD2<Double>(0, 0)
        for v in q { centre += v / Double(n) }
        // For each point of the outline: itself, the way out from the block, and itself pulled in by the bevel.
        var edge: [(v: SIMD2<Double>, out: SIMD2<Double>, inner: SIMD2<Double>)] = []
        for (i, v) in q.enumerated() {
            let a = q[(i - 1 + n) % n], b = q[(i + 1) % n]
            let t = toward(b.x - a.x, b.y - a.y)
            var out = SIMD2<Double>(t.y, -t.x)
            let from = v - centre
            if from.x * out.x + from.y * out.y < 0 { out = SIMD2(-out.x, -out.y) }
            edge.append((v: v, out: out, inner: v - out * bevel))
        }
        let layers: [(z: Double, inner: Bool)] = [(-h, true), (-h + bevel, false), (h - bevel, false), (h, true)]
        for s in 0..<3 {
            let lean: Double = s == 0 ? -0.9 : s == 2 ? 0.9 : 0
            func point(_ i: Int, _ layer: Int) -> MeshVertex {
                let o = edge[i]
                let p = layers[layer].inner ? o.inner : o.v
                return corner(V3(p.x, p.y, z + layers[layer].z), V3(o.out.x, o.out.y, lean).normalized, part, 0)
            }
            for i in 0..<n {
                let j = (i + 1) % n
                let a = point(i, s), c = point(j, s + 1)
                triangle(a, point(j, s), c)
                triangle(a, c, point(i, s + 1))
            }
        }
        for s in [-1.0, 1.0] {
            let normal = V3(0, 0, s)
            let middle = corner(V3(centre.x, centre.y, z + s * h), normal, part, 0)
            for i in 0..<n {
                let a = edge[i].inner, b = edge[(i + 1) % n].inner
                triangle(middle, corner(V3(a.x, a.y, z + s * h), normal, part, 0),
                         corner(V3(b.x, b.y, z + s * h), normal, part, 0))
            }
        }
        for s in [-1.0, 1.0] {
            path(edge.map { V3($0.inner.x, $0.inner.y, z + s * h) }, part, w, l, closed: true)
            path(edge.map { V3($0.v.x, $0.v.y, z + s * (h - bevel)) }, part, w * 0.7, l * 0.45, closed: true)
        }
        for i in stride(from: 2, to: n, by: 5) {
            let v = edge[i].v
            seg(V3(v.x, v.y, z - h + bevel), V3(v.x, v.y, z + h - bevel), part, w * 0.7, l * 0.5)
        }
    }

    // MARK: - The bike

    /// 20 x 5 rear and 20 x 4.5 front, 36 spokes each, then the brake rotors.
    mutating func wheels() {
        let rear = BikeModel.rearAxle, front = BikeModel.frontAxle
        wheel(rear, .rear, 0.318, 0.06, hubRadius: 0.082)
        wheel(front, .front, 0.308, 0.055, hubRadius: 0.03)
        disc(front, 0.028, 0.05, .front, sides: 20)
        let rotors: [(V3, Double, Double, Part)] = [(front, 0.1015, -0.062, .front), (rear, 0.09, -0.066, .rear)]
        for (c, r, z, part) in rotors {
            let centre = V3(c.x, c.y, z)
            path(circle(centre, r, 48), part, 0.9, 0.8, closed: true)
            path(circle(centre, r * 0.76, 48), part, 0.6, 0.5, closed: true)
            for i in 0..<18 {
                let a = Double(i) / 18 * tau
                seg(ring(centre, r * 0.78, a), ring(centre, r * 0.97, a + 0.16), part, 0.5, 0.4)
            }
        }
    }

    private mutating func wheel(_ c: V3, _ part: Part, _ radius: Double, _ tyre: Double, hubRadius: Double) {
        let major = radius - tyre
        tube(circle(c, major, 56), tyre, part, w: 1.5, l: 1, closed: true, sides: 12)
        for z in [-0.034, 0.034] {
            path(circle(V3(c.x, c.y, z), 0.203, 48), part, 0.8, 0.75, closed: true)
            path(circle(V3(c.x, c.y, z * 0.8), 0.19, 48), part, 0.6, 0.5, closed: true)
        }
        tube(circle(c, 0.197, 40), 0.012, part, w: 0.01, l: 0, closed: true, sides: 6)
        // Tread.
        for i in 0..<44 {
            let a = Double(i) / 44 * tau
            for s in [-1.0, 1.0] {
                func tread(_ q: Double) -> V3 {
                    let m: Double = major + cos(q) * tyre * 1.01
                    let lag: Double = s > 0 ? 0.035 : 0
                    let b: Double = a + lag + abs(q) * 0.05
                    return V3(c.x + cos(b) * m, c.y + sin(b) * m, s * sin(q) * tyre * 1.01)
                }
                path([tread(0.12), tread(0.55), tread(0.95)], part, 0.7, 0.5)
            }
        }
        // Spokes, laced to alternate sides of the hub.
        for i in 0..<36 {
            let a = Double(i) / 36 * tau
            let s: Double = i % 2 == 1 ? 1 : -1
            let lace: Double = i % 4 < 2 ? 0.42 : -0.42
            seg(ring(V3(c.x, c.y, s * 0.042), hubRadius, a + lace), ring(V3(c.x, c.y, s * 0.01), 0.192, a),
                part, 0.55, 0.5)
        }
    }

    /// Geared hub motor: shell, stator with 18 teeth, three planets and the sun.
    mutating func motor() {
        let axle = BikeModel.rearAxle
        let y = axle.y
        disc(axle, 0.088, 0.052, .hub, w: 1.4)
        for z in [-0.052, 0.052] {
            for r in [0.07, 0.046, 0.024] {
                path(circle(V3(0, y, z * 1.01), r, 40), .hub, 0.7, 0.6, closed: true)
            }
            for i in 0..<9 {
                let a = Double(i) / 9 * tau
                let bolt = V3(cos(a) * 0.058, y + sin(a) * 0.058, z * 1.02)
                path(circle(bolt, 0.004, 6), .hub, 0.6, 0.6, closed: true)
            }
        }
        for z in [-0.022, 0.022] {
            path(circle(V3(0, y, z), 0.072, 54), .stator, 0.9, 0.9, 1, closed: true)
            path(circle(V3(0, y, z), 0.036, 36), .stator, 0.8, 0.8, 1, closed: true)
        }
        for i in 0..<18 {
            let a = Double(i) / 18 * tau
            func tooth(_ r: Double, _ d: Double, _ z: Double) -> V3 {
                V3(cos(a + d) * r, y + sin(a + d) * r, z)
            }
            for j in 0..<4 {
                let r: Double = 0.044 + Double(j) * 0.006
                let d: Double = 0.05 + 0.012 * Double(j)
                path([tooth(r, -d, 0.024), tooth(r, d, 0.024), tooth(r, d, -0.024), tooth(r, -d, -0.024)],
                     .stator, 0.7, 0.95, 1, closed: true)
            }
            path([tooth(0.068, -0.13, 0.022), tooth(0.068, 0.13, 0.022),
                  tooth(0.068, 0.13, -0.022), tooth(0.068, -0.13, -0.022)], .stator, 0.7, 0.6, 1, closed: true)
        }
        for i in 0..<3 {
            let a = Double(i) / 3 * tau + 0.5
            let c = V3(cos(a) * 0.036, y + sin(a) * 0.036, 0.038)
            path(gear(c, 44, 0.0195, 0.017), .planet, 0.8, 1, 1, closed: true)
            path(circle(c, 0.007, 12), .planet, 0.7, 0.8, 1, closed: true)
        }
        path(gear(V3(0, y, 0.038), 48, 0.0165, 0.014), .planet, 0.8, 1, 1, closed: true)
        tube([V3(0, y, -0.1), V3(0, y, 0.1)], 0.009, .swing, sides: 10)
    }

    mutating func frame() {
        tube([V3(0.93, 0.79, 0), V3(0.885, 0.895, 0)], 0.029, .frame, w: 1.2)
        tube([V3(0.925, 0.80, 0), V3(0.80, 0.60, 0), V3(0.585, 0.385, 0), V3(0.47, 0.33, 0)], 0.029, .frame, w: 1.3)
        tube([V3(0.90, 0.855, 0), V3(0.70, 0.695, 0), V3(0.47, 0.655, 0)], 0.022, .frame, w: 1.1)
        tube([V3(0.47, 0.34, 0), V3(0.455, 0.50, 0), V3(0.45, 0.665, 0)], 0.022, .frame, w: 1.1)
        for s in [-1.0, 1.0] {
            tube([V3(0.46, 0.655, s * 0.03), V3(0.30, 0.715, s * 0.058), V3(0.05, 0.765, s * 0.058)],
                 0.012, .frame, w: 0.9, l: 0.85, sides: 8)
            tube([V3(0.45, 0.52, s * 0.03), V3(0.27, 0.715, s * 0.055)], 0.010, .frame, w: 0.8, l: 0.8, sides: 8)
        }
        disc(BikeModel.bottomBracket, 0.03, 0.045, .frame, sides: 20)
    }

    /// Swingarm and the piggyback coil shock.
    mutating func swingarm() {
        for s in [-1.0, 1.0] {
            tube([V3(0.435, 0.39, s * 0.05), V3(0.30, 0.372, s * 0.092), V3(0.0, 0.318, s * 0.097)],
                 0.017, .swing, w: 1.1)
        }
        tube([V3(0.345, 0.385, -0.09), V3(0.345, 0.385, 0.09)], 0.013, .swing, w: 0.9, sides: 8)

        let a = V3(0.335, 0.40, 0), b = V3(0.425, 0.61, 0)
        let d: V3 = b - a
        let n = d.normalized
        let s = n.cross(V3(0, 0, 1)).normalized
        tube([a, a + d * 0.45], 0.011, .swing, w: 0.8, sides: 8)
        tube([a + d * 0.5, b], 0.020, .swing, w: 0.9, sides: 10)
        let coil: [V3] = (0...110).map { i in
            let t = Double(i) / 110, q = t * tau * 7
            let along: V3 = a + d * (0.08 + 0.8 * t)
            let around: V3 = s * (cos(q) * 0.03) + V3(0, 0, sin(q) * 0.03)
            return along + around
        }
        path(coil, .swing, 1, 0.9)
        tube([b + V3(-0.045, -0.10, 0), b + V3(-0.035, 0.0, 0)], 0.015, .swing, w: 0.8, sides: 8)
    }

    /// The battery that looks like a tank, and its cells: 21700 size, drawn across.
    mutating func battery() {
        block([Corner(0.50, 0.705, 0.02), Corner(0.52, 0.815, 0.03), Corner(0.60, 0.855, 0.05),
               Corner(0.80, 0.885, 0.04), Corner(0.862, 0.865, 0.03), Corner(0.835, 0.795, 0.03),
               Corner(0.735, 0.715, 0.02)], 0.082, 0.024, .shell, r: 0.02, w: 1.3)
        for z in [0.083, -0.083] {
            path([V3(0.56, 0.80, z), V3(0.76, 0.832, z), V3(0.80, 0.812, z), V3(0.735, 0.755, z), V3(0.56, 0.738, z)],
                 .shell, 0.7, 0.5, closed: true)
        }
        for i in 0..<13 {
            for j in 0..<4 {
                let column = Double(i), row = Double(j)
                let x: Double = 0.527 + column * 0.0232 + Double(j % 2) * 0.0116
                let y: Double = 0.726 + row * 0.0235 + column * 0.0012
                let limit: Double = x > 0.74 ? (x - 0.74) * 1.05 : 0
                // Outside the case.
                if y - 0.012 < 0.716 + limit || y > 0.80 + (x - 0.5) * 0.17 || x > 0.835 { continue }
                for z in [-0.036, 0.036] {
                    path(circle(V3(x, y, z), 0.0105, 10), .cells, 0.7, 0.9, 1, closed: true)
                }
                seg(V3(x - 0.0105, y, -0.036), V3(x - 0.0105, y, 0.036), .cells, 0.5, 0.45, 1)
                seg(V3(x + 0.0105, y, -0.036), V3(x + 0.0105, y, 0.036), .cells, 0.5, 0.45, 1)
            }
        }
    }

    /// Cast case with fins, and the board inside it.
    mutating func controller() {
        block([Corner(0.505, 0.45), Corner(0.505, 0.60), Corner(0.64, 0.60), Corner(0.64, 0.45)],
              0.034, 0.006, .lid, r: 0.01, w: 1.1)
        for i in 0..<8 {
            let y: Double = 0.466 + Double(i) * 0.0168
            seg(V3(0.515, y, 0.0345), V3(0.63, y, 0.0345), .lid, 0.6, 0.5)
            seg(V3(0.515, y, -0.0345), V3(0.63, y, -0.0345), .lid, 0.6, 0.5)
        }
        path([V3(0.512, 0.457, 0), V3(0.633, 0.457, 0), V3(0.633, 0.593, 0), V3(0.512, 0.593, 0)],
             .board, 0.9, 1, 1, closed: true)
        for i in 0..<6 {
            let x: Double = 0.522 + Double(i) * 0.0185
            path([V3(x, 0.565, 0.001), V3(x + 0.012, 0.565, 0.001), V3(x + 0.012, 0.585, 0.001), V3(x, 0.585, 0.001)],
                 .board, 0.7, 0.9, 1, closed: true)
            seg(V3(x + 0.006, 0.565, 0.001), V3(x + 0.006, 0.548, 0.001), .board, 0.6, 0.7, 1)
        }
        path([V3(0.555, 0.50, 0.002), V3(0.585, 0.50, 0.002), V3(0.585, 0.53, 0.002), V3(0.555, 0.53, 0.002)],
             .board, 0.9, 1, 1, closed: true)
        for i in 0..<8 {
            let y: Double = 0.503 + Double(i) * 0.0034
            seg(V3(0.549, y, 0.002), V3(0.555, y, 0.002), .board, 0.5, 0.7, 1)
            seg(V3(0.585, y, 0.002), V3(0.591, y, 0.002), .board, 0.5, 0.7, 1)
        }
        for x in [0.525, 0.612] {
            path(circle(V3(x, 0.475, 0.004), 0.011, 14), .board, 0.8, 0.9, 1, closed: true)
        }
        for i in 0..<5 {
            let step: Double = Double(i) * 0.005
            path([V3(0.592, 0.505 + step, 0.001), V3(0.606, 0.505 + step, 0.001), V3(0.612, 0.548, 0.001)],
                 .board, 0.5, 0.5, 1)
        }
    }

    mutating func seat() {
        block([Corner(0.035, 0.775, 0.015), Corner(0.03, 0.812, 0.02), Corner(0.10, 0.832, 0.05),
               Corner(0.36, 0.822, 0.06), Corner(0.475, 0.83, 0.03), Corner(0.492, 0.80, 0.02),
               Corner(0.485, 0.765, 0.015)], 0.092, 0.022, .seat, w: 1.2)
        // Stitching.
        for i in 0..<7 {
            let x: Double = 0.10 + Double(i) * 0.05
            path([V3(x, 0.78, 0.093), V3(x + 0.012, 0.815, 0.088), V3(x + 0.016, 0.829, 0.05),
                  V3(x + 0.016, 0.829, -0.05), V3(x + 0.012, 0.815, -0.088), V3(x, 0.78, -0.093)], .seat, 0.55, 0.4)
        }
    }

    /// Inverted fork, front axle, bars, grips, levers and screen.
    mutating func front() {
        for s in [-1.0, 1.0] {
            let u = V3(-0.40, 0.915, 0).normalized
            let a = V3(1.168, 0.308, s * 0.082), b = V3(1.125, 0.345, s * 0.082)
            let top: V3 = b + u * 0.485
            tube([a, b, b + u * 0.17], 0.0165, .fork, w: 1, sides: 10)
            tube([b + u * 0.15, top], 0.026, .fork, w: 1.2, sides: 12)
            seg(b + u * 0.44, V3(0.935, 0.79, 0), .fork, 0.8, 0.6)
        }
        for y in [0.785, 0.70] {
            let x: Double = y > 0.75 ? 0.938 : 0.975
            tube([V3(x, y, -0.085), V3(x - 0.012, y + 0.004, 0), V3(x, y, 0.085)], 0.013, .fork, w: 0.9, sides: 8)
        }
        tube([V3(1.168, 0.308, -0.095), V3(1.168, 0.308, 0.095)], 0.010, .fork, sides: 10)

        tube([V3(0.882, 0.90, 0), V3(0.872, 0.945, 0)], 0.021, .bars, sides: 10)
        tube([V3(0.80, 1.115, -0.35), V3(0.835, 1.12, -0.19), V3(0.875, 0.955, -0.075), V3(0.876, 0.95, 0),
              V3(0.875, 0.955, 0.075), V3(0.835, 1.12, 0.19), V3(0.80, 1.115, 0.35)], 0.012, .bars, w: 1.1, sides: 8)
        tube([V3(0.845, 1.085, -0.105), V3(0.845, 1.085, 0.105)], 0.009, .bars, w: 0.8, sides: 8)
        for s in [-1.0, 1.0] {
            tube([V3(0.823, 1.118, s * 0.235), V3(0.80, 1.115, s * 0.35)], 0.0165, .bars, w: 1, sides: 10)
            tube([V3(0.84, 1.112, s * 0.2), V3(0.88, 1.085, s * 0.25), V3(0.868, 1.075, s * 0.33)],
                 0.005, .bars, w: 0.7, l: 0.8, sides: 6)
        }
        disc(V3(0.845, 1.10, 0), 0.024, 0.032, .bars, sides: 16)
    }

    /// Headlight, plate and fenders.
    mutating func lampAndFenders() {
        tube([V3(1.0, 0.862, 0), V3(1.035, 0.850, 0)], 0.056, .lamp, w: 1.1, sides: 24)
        let lensUp = V3(0.324, 0.946, 0)
        for r in [0.042, 0.02] {
            let lens: [V3] = (0..<28).map { j in
                let q = Double(j) / 28 * tau
                let offset: V3 = lensUp * (cos(q) * r) + V3(0, 0, sin(q) * r)
                return V3(1.037, 0.849, 0) + offset
            }
            path(lens, .lamp, 0.7, 0.8, closed: true)
        }
        path([V3(0.985, 0.935, -0.05), V3(0.985, 0.935, 0.05), V3(1.01, 0.86, 0.085), V3(1.02, 0.79, 0.055),
              V3(1.02, 0.79, -0.055), V3(1.01, 0.86, -0.085)], .lamp, 1, 0.8, closed: true)

        let fenders: [(V3, Double, Double, Double)] = [(BikeModel.rearAxle, 0.348, 0.55, 1.95),
                                                       (BikeModel.frontAxle, 0.336, 0.75, 2.35)]
        for (c, radius, a0, a1) in fenders {
            for z in [-0.052, 0, 0.052] {
                let arc = circle(V3(c.x, c.y, z), radius - abs(z) * 0.18, 22, a0, a1)
                path(arc, .lamp, z == 0 ? 0.6 : 0.9, z == 0 ? 0.4 : 0.8)
            }
            for a in [a0, a1] {
                seg(ring(V3(c.x, c.y, -0.052), radius - 0.01, a), ring(V3(c.x, c.y, 0.052), radius - 0.01, a),
                    .lamp, 0.9, 0.8)
            }
        }
    }

    /// Chainring, cranks, pedals and chain.
    mutating func cranks() {
        let bb = BikeModel.bottomBracket
        let y = BikeModel.rearAxle.y
        let c = V3(bb.x, bb.y, 0.066)
        path(gear(c, 144, 0.0745, 0.0705), .crank, 0.8, 0.8, closed: true)
        path(circle(c, 0.055, 36), .crank, 0.6, 0.5, closed: true)
        for i in 0..<5 {
            let a = Double(i) / 5 * tau
            seg(ring(c, 0.018, a), ring(c, 0.055, a), .crank, 0.8, 0.6)
        }
        for s in [-1.0, 1.0] {
            let e = V3(bb.x + s * 0.12, bb.y - s * 0.035, s * 0.088)
            tube([V3(bb.x, bb.y, s * 0.08), e], 0.010, .crank, w: 0.9, sides: 8)
            block([Corner(e.x - 0.05, e.y - 0.008), Corner(e.x - 0.05, e.y + 0.008),
                   Corner(e.x + 0.05, e.y + 0.008), Corner(e.x + 0.05, e.y - 0.008)],
                  0.045, 0.004, .crank, r: 0.006, w: 0.8, l: 0.8, z: s * 0.14)
        }
        seg(V3(0, y + 0.034, 0.066), V3(bb.x, bb.y + 0.0745, 0.066), .crank, 0.9, 0.6)
        seg(V3(0, y - 0.034, 0.066), V3(bb.x, bb.y - 0.0745, 0.066), .crank, 0.9, 0.6)
        path(circle(V3(0, y, 0.066), 0.034, 32), .crank, 0.8, 0.7, closed: true)
    }
}
