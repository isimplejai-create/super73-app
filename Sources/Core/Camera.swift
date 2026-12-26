import Foundation

/// The camera: ten springs, and the matrix they make (app.js, `cam`, `placeCam`, `buildCam`, `proj`).
struct SceneCamera {
    private static func spring(_ v: Double) -> Spring { Spring(v, 90, 19) }

    private var x = spring(0), y = spring(0), z = spring(0)
    private var yaw = spring(0), pitch = spring(0), roll = spring(0)
    private var span = spring(2), fov = spring(0.4)
    private var sx = spring(0), sy = spring(0)
    private var width = 1.0, height = 1.0

    private(set) var viewProjection = Mat4.identity
    private(set) var eye = V3(0, 0, 1)

    /// Height, on the bike's side, of the middle of the picture.
    var lookingAtY: Double { y.v }
    var rollAngle: Double { roll.v }
    /// Points per metre at the point looked at.
    var pointsPerMeter: Double { width / span.v }
    /// How far away the point looked at is.
    var distance: Double { span.v / (2 * tan(fov.v / 2)) }

    mutating func aim(_ target: CameraTarget) {
        x.t = target.x
        y.t = target.y
        z.t = target.z
        yaw.t = target.yaw
        pitch.t = target.pitch
        roll.t = target.roll
        span.t = target.span
        fov.t = target.fov
        sx.t = target.sx
        sy.t = target.sy
    }

    /// Ends the flight: everything is where it was going.
    mutating func jump() {
        x.set(x.t)
        y.set(y.t)
        z.set(z.t)
        yaw.set(yaw.t)
        pitch.set(pitch.t)
        roll.set(roll.t)
        span.set(span.t)
        fov.set(fov.t)
        sx.set(sx.t)
        sy.set(sy.t)
    }

    mutating func step(_ dt: Double) {
        x.step(dt)
        y.step(dt)
        z.step(dt)
        yaw.step(dt)
        pitch.step(dt)
        roll.step(dt)
        span.step(dt)
        fov.step(dt)
        sx.step(dt)
        sy.step(dt)
    }

    /// Nothing left that would move a line by half a point.
    var isStill: Bool {
        x.isAtRest(4e-4) && y.isAtRest(4e-4) && z.isAtRest(4e-4)
            && yaw.isAtRest(4e-4) && pitch.isAtRest(4e-4) && roll.isAtRest(4e-4)
            && span.isAtRest(4e-4) && fov.isAtRest(4e-4) && sx.isAtRest(0.1) && sy.isAtRest(0.1)
    }

    /// `turn` and `lean` are what the finger and the tilt of the phone add to the camera's own angles.
    mutating func look(width: Double, height: Double, turn: Double, lean: Double) {
        self.width = width
        self.height = height
        let th = tan(fov.v / 2), far = distance
        let a = yaw.v + turn
        let p = (pitch.v + lean).clamped(-1.35, 1.45)
        let forward = V3(-sin(a) * cos(p), sin(p), cos(a) * cos(p))
        eye = V3(x.v, y.v, z.v) + forward * far
        let level = V3(0, 1, 0).cross(forward).normalized
        let upright = forward.cross(level)
        let c = cos(roll.v), s = sin(roll.v)
        let right: V3 = level * c + upright * s
        let up: V3 = upright * c - level * s

        let view = Mat4([Float(right.x), Float(up.x), Float(forward.x), 0,
                         Float(right.y), Float(up.y), Float(forward.y), 0,
                         Float(right.z), Float(up.z), Float(forward.z), 0,
                         Float(-right.dot(eye)), Float(-up.dot(eye)), Float(-forward.dot(eye)), 1])
        // Metal wants z from 0 (near) to 1 (far) after the divide, where the mockup's WebGL had -1 to 1.
        // Only these two depth numbers differ from app.js: x, y and w, and so every place on the screen, are the same.
        let near = max(0.03, far * 0.05), end = far + 14
        let depth = -end / (end - near), depthShift = -end * near / (end - near)
        let lens = Mat4(c0: SIMD4(Float(1 / th), 0, 0, 0),
                        c1: SIMD4(0, Float(width / height / th), 0, 0),
                        c2: SIMD4(Float(-sx.v * 2 / width), Float(sy.v * 2 / height), Float(depth), -1),
                        c3: SIMD4(0, 0, Float(depthShift), 0))
        viewProjection = lens * view
    }

    /// Points from the top left, and the distance in front of the camera.
    func project(_ p: V3) -> (x: Double, y: Double, w: Double) {
        let q = viewProjection.transform(p)
        return (x: (q.x / q.w * 0.5 + 0.5) * width, y: (0.5 - q.y / q.w * 0.5) * height, w: q.w)
    }
}

extension Spring {
    /// Closer to its target than `epsilon`, and too slow to leave it again.
    func isAtRest(_ epsilon: Double) -> Bool {
        abs(v - t) < epsilon && abs(s) < epsilon * 10
    }
}

extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { self < low ? low : self > high ? high : self }
    /// This far, 0 to 1, of the way to `other`.
    func mixed(_ other: Double, _ part: Double) -> Double { self + (other - self) * part }
}
