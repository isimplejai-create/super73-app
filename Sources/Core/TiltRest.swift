import Foundation

/// Turns gravity into how far the phone is tilted from how it is usually held, in steps of 22 degrees.
/// "Usually" follows slowly, so it does not matter whether the phone is in a hand or on the handlebar.
struct TiltRest {
    private static let unit = 22 * Double.pi / 180
    private static let settle = 3.0  // seconds

    private var rest: (side: Double, pitch: Double)?
    private var last = (x: 0.0, y: 0.0)

    mutating func update(_ gx: Double, _ gy: Double, _ gz: Double, dt: Double) -> (x: Double, y: Double) {
        guard gx.isFinite, gy.isFinite, gz.isFinite, dt.isFinite else { return last }
        let side = atan2(gx, (gy * gy + gz * gz).squareRoot()), pitch = atan2(-gy, -gz)
        guard var r = rest else {
            rest = (side, pitch)
            return last
        }
        var ahead = pitch - r.pitch
        if ahead > .pi { ahead -= 2 * .pi }
        if ahead < -.pi { ahead += 2 * .pi }
        last = (((side - r.side) / Self.unit).clamped(-1.4, 1.4), (ahead / Self.unit).clamped(-1.4, 1.4))
        let part = 1 - exp(-max(0, dt) / Self.settle)
        r.side += (side - r.side) * part
        r.pitch += ahead * part
        rest = r
        return last
    }

    mutating func forget() {
        rest = nil
        last = (0, 0)
    }
}
