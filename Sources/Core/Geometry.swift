import Foundation

/// Bike space: metres, x from the rear axle toward the front, y up from the ground, +z the right side.
typealias V3 = SIMD3<Double>

/// Methods, not free functions, so they never compete with simd's in files that import it.
extension SIMD3 where Scalar == Double {
    func dot(_ o: V3) -> Double { x * o.x + y * o.y + z * o.z }

    func cross(_ o: V3) -> V3 {
        V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
    }

    var length: Double { dot(self).squareRoot() }

    /// A zero vector stays zero instead of turning into NaN, as in the mockup.
    var normalized: V3 {
        let l = length
        return l == 0 ? self : self / l
    }
}

/// Column major, the same memory as simd_float4x4, so a shader can be given it as it is.
struct Mat4: Equatable {
    var c0, c1, c2, c3: SIMD4<Float>
}

extension Mat4 {
    static let identity = Mat4(c0: SIMD4(1, 0, 0, 0), c1: SIMD4(0, 1, 0, 0),
                               c2: SIMD4(0, 0, 1, 0), c3: SIMD4(0, 0, 0, 1))

    /// 16 numbers, column by column.
    init(_ m: [Float]) {
        self.init(c0: SIMD4(m[0], m[1], m[2], m[3]), c1: SIMD4(m[4], m[5], m[6], m[7]),
                  c2: SIMD4(m[8], m[9], m[10], m[11]), c3: SIMD4(m[12], m[13], m[14], m[15]))
    }

    /// Sums in Double and rounds once, like the mockup's matrices.
    static func * (a: Mat4, b: Mat4) -> Mat4 {
        func column(_ c: SIMD4<Float>) -> SIMD4<Float> {
            SIMD4<Float>(a.apply(SIMD4<Double>(c)))
        }
        return Mat4(c0: column(b.c0), c1: column(b.c1), c2: column(b.c2), c3: column(b.c3))
    }

    /// Where a point lands. The fourth number is w, which a projection divides by.
    func transform(_ p: V3) -> SIMD4<Double> {
        apply(SIMD4<Double>(p.x, p.y, p.z, 1))
    }

    private func apply(_ v: SIMD4<Double>) -> SIMD4<Double> {
        var out: SIMD4<Double> = SIMD4<Double>(c0) * v.x
        out += SIMD4<Double>(c1) * v.y
        out += SIMD4<Double>(c2) * v.z
        out += SIMD4<Double>(c3) * v.w
        return out
    }
}
