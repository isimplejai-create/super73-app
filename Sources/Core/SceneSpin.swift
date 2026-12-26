import Foundation

/// What a finger can set in motion, and how it slows down: the bike as a whole, and its rear wheel (app.js, `frame`).
struct SceneSpin {
    /// Turned and leaned by a finger, radians on top of the camera's own angles.
    private(set) var turn = 0.0, lean = 0.0
    private var turnSpeed = 0.0, leanSpeed = 0.0
    /// The turn eases back to nothing after a trip to another place.
    private var goingHome = false

    private(set) var wheel = 0.0
    private var wheelSpeed = 0.0, spokesPassed = 0.0

    var isStill: Bool {
        wheelSpeed == 0 && abs(turnSpeed) < 3e-3 && abs(leanSpeed) < 3e-3 && abs(lean) <= 0.9
            && !(goingHome && (abs(turn) > 3e-3 || abs(lean) > 3e-3))
    }

    /// What was let go of keeps moving, and slows down. Returns how many spoke marks went by.
    mutating func coast(_ dt: Double, bikeHeld: Bool, wheelHeld: Bool) -> Int {
        if !bikeHeld {
            turn += turnSpeed * dt
            lean += leanSpeed * dt
            let slower = exp(-dt * 2.6)
            turnSpeed *= slower
            leanSpeed *= slower
            // Seen from right above or below, the bike leans back by itself.
            if goingHome || abs(lean) > 0.9 { lean *= exp(-dt * (goingHome ? 6 : 1.5)) }
            if goingHome { turn *= exp(-dt * 6) }
            if goingHome && abs(turn) < 0.002 && abs(lean) < 0.002 { goingHome = false }
        }
        if !wheelHeld {
            wheelSpeed *= exp(-dt * 0.42)
            if abs(wheelSpeed) < 0.05 { wheelSpeed = 0 }
            wheel += wheelSpeed * dt
        }
        let passed = (wheel / (2 * .pi / 18)).rounded(.down)
        defer { spokesPassed = passed }
        return Int(min(20, abs(passed - spokesPassed)))
    }

    mutating func goHome() {
        turn = turn.halfTurn
        turnSpeed = 0
        leanSpeed = 0
        goingHome = true
    }

    /// Reduce Motion: at once where it was going, and nothing glides there. The wheel is a finger's own doing and turns on.
    mutating func settle(held: Bool) {
        if goingHome { (turn, lean, goingHome) = (0, 0, false) }
        guard !held else { return }
        stopBike()
        lean = lean.clamped(-0.9, 0.9)
    }

    mutating func reset() {
        (turn, lean, turnSpeed, leanSpeed, goingHome) = (0, 0, 0, 0, false)
        stopWheel()
    }

    mutating func holdBike() {
        stopBike()
        goingHome = false
    }

    mutating func stopBike() { (turnSpeed, leanSpeed) = (0, 0) }
    mutating func stopWheel() { wheelSpeed = 0 }

    mutating func turnBike(_ d: SIMD2<Double>, speed: SIMD2<Double>?) {
        turn += d.x
        lean += d.y
        guard let v = speed else { return }
        turnSpeed = turnSpeed.mixed(v.x, 0.35)
        leanSpeed = leanSpeed.mixed(v.y, 0.35)
    }

    mutating func turnWheel(_ d: Double, speed: Double?) {
        wheel += d
        if let v = speed { wheelSpeed = wheelSpeed.mixed(v.clamped(-70, 70), 0.45) }
    }
}
