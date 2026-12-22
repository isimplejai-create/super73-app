import Foundation

// r340 wheelie assist, phone side: pitch filter, control law, code encoder, calibration maths, safety checks.
// Follows wheelie_design.md section 4 (r340) and the simulation class Page340. Pure logic, no frameworks
// beyond Foundation. Python twin: reference/protocol_ref.py

// MARK: - Settings

struct WheelieSettings: Codable, Equatable {
    /// Power is zero at and above this pitch. First-ride default 16 degrees.
    var limitDeg: Double = 16
    /// Highest power the assist hands out, percent of full +4. First-ride default 50 %.
    var maxPowerPct: Int = 50
    /// Advanced: the fade starts this many degrees below the limit.
    var bandDeg: Double = 12
    /// Advanced: look-ahead while the front is rising / falling.
    var lookUpS: Double = 0.30
    var lookDownS: Double = 0.15

    static let limitRange: ClosedRange<Double> = 14...34
    static let limitStep: Double = 2
    static let maxPowerChoices = [50, 62, 75, 88, 100]
    static let bandRange: ClosedRange<Double> = 6...20
    static let lookUpRange: ClosedRange<Double> = 0.15...0.45
    static let lookDownRange: ClosedRange<Double> = 0.05...0.30

    var cmax: Double { Double(maxPowerPct) / 100.0 }

    func clamped() -> WheelieSettings {
        var s = self
        s.limitDeg = min(max(limitDeg, Self.limitRange.lowerBound), Self.limitRange.upperBound)
        if !Self.maxPowerChoices.contains(maxPowerPct) { s.maxPowerPct = 50 }
        s.bandDeg = min(max(bandDeg, Self.bandRange.lowerBound), Self.bandRange.upperBound)
        s.lookUpS = min(max(lookUpS, Self.lookUpRange.lowerBound), Self.lookUpRange.upperBound)
        s.lookDownS = min(max(lookDownS, Self.lookDownRange.lowerBound), Self.lookDownRange.upperBound)
        return s
    }
}

// MARK: - Pitch filter

/// Gyro-led pitch: angle = integral of the gyro rate about the calibrated axis, plus an accelerometer trim of
/// (accelerometer angle - angle) / 1 s limited to 1.5 deg/s. Rate for the control law: 50 ms low-pass.
struct PitchFilter {
    var tauRate = 0.05
    var trimTau = 1.0
    var trimMax = 1.5
    private(set) var pitch = 0.0
    private(set) var rate = 0.0

    mutating func reset(pitch: Double) {
        self.pitch = pitch
        rate = 0
    }

    mutating func update(dt: Double, rawRate: Double, accelAngle: Double) {
        if dt <= 0 || dt > 0.5 { return }
        let a = dt / (tauRate + dt)
        rate += a * (rawRate - rate)
        var trim = (accelAngle - pitch) / trimTau
        trim = max(-trimMax, min(trimMax, trim))
        pitch += (rawRate + trim) * dt
    }
}

// MARK: - Control law

/// Progressive fade with rate damping, levels 0...8 (12.5 % each). Evaluated every 50 ms.
///   T = lookUp if rate > 0 else lookDown;  pred = pitch + T * rate
///   c = clamp((limit - pred) / band, 0, 1) * maxPower;  c = 0 at or above the limit
///   at limit + 6 latch c = 0 until pitch < 8 degrees for 0.3 s
///   level = c * 8, down at once (rounded down); a rise needs c * 8 >= level + 1.35
/// App deviation (topSnap): once c is back at max power the level returns to the top for that max power;
/// without it the hysteresis could never climb back to an integer top (4 at 50 %).
struct ControlLaw {
    static let hyst = 0.35
    static let hard = 6.0
    static let rearmBelow = 8.0
    static let rearmHold = 0.3

    var limit: Double
    var band: Double
    var lookUp: Double
    var lookDown: Double
    var cmax: Double
    var topSnap = true

    private(set) var level = 8
    private(set) var c = 0.0
    private(set) var latched = false
    private var lowSince: Double? = nil

    init(limit: Double, band: Double, lookUp: Double, lookDown: Double, cmax: Double, topSnap: Bool = true) {
        self.limit = limit
        self.band = band
        self.lookUp = lookUp
        self.lookDown = lookDown
        self.cmax = cmax
        self.topSnap = topSnap
        self.c = cmax
    }

    init(settings: WheelieSettings) {
        self.init(limit: settings.limitDeg, band: settings.bandDeg, lookUp: settings.lookUpS,
                  lookDown: settings.lookDownS, cmax: settings.cmax)
    }

    var top: Int { min(8, Int((cmax * 8.0 + 1e-9).rounded(.down))) }

    mutating func reset() {
        level = 8
        latched = false
        lowSince = nil
    }

    @discardableResult
    mutating func step(t: Double, pitch: Double, rate: Double) -> Int {
        let cut = limit
        let look = rate > 0 ? lookUp : lookDown
        let pred = pitch + look * rate
        var cc = (cut - pred) / band
        if pitch >= cut { cc = 0.0 }
        if pitch >= cut + Self.hard { latched = true }
        if latched {
            if pitch < Self.rearmBelow {
                if lowSince == nil { lowSince = t }
                if let since = lowSince, t - since > Self.rearmHold { latched = false }
            } else {
                lowSince = nil
            }
            cc = 0.0
        }
        c = max(0.0, min(1.0, cc)) * cmax
        let x = c * 8.0
        if x < Double(level) {
            level = Int(x.rounded(.down))
        } else {
            if x >= Double(level) + 1.0 + Self.hyst {
                level = min(8, Int((x - Self.hyst).rounded(.down)))
            }
            if topSnap && x >= cmax * 8.0 - 1e-9 && level < top {
                level = top
            }
        }
        return level
    }
}

// MARK: - r340 code encoder

/// Level k (0...8) is sent on the drive-mode byte as the codes k+2 and k+3, alternating every >= 150 ms; the
/// lower code goes first after a level change. The r340 controller uses the lower of the last two distinct
/// codes, so levels are absolute and any change of the byte is the heartbeat.
/// App deviation (fastFall): on a fall the new lower code is sent at once instead of waiting for the flip.
struct CodeEncoder {
    static let heartbeat = 0.150
    var fastFall = true
    private(set) var lastCode: Int? = nil
    private var lastFlip = -1.0
    private var levelSent: Int? = nil

    init(fastFall: Bool = true) { self.fastFall = fastFall }

    mutating func reset() {
        lastCode = nil
        lastFlip = -1.0
        levelSent = nil
    }

    mutating func next(t: Double, level k: Int) -> Int {
        let base = k + 2
        let last = lastCode
        var falling = false
        if let sent = levelSent, k < sent { falling = true }
        var code: Int
        if let l = last, !(l < base || l > base + 1), !(fastFall && falling && l != base) {
            if t - lastFlip >= Self.heartbeat - 1e-9 {
                code = (l == base) ? base + 1 : base
            } else if let sent = levelSent, k > sent, l == base {
                code = base + 1
            } else {
                code = l
            }
        } else {
            code = base
        }
        if code != last { lastFlip = t }
        lastCode = code
        levelSent = k
        return code
    }
}

// MARK: - Vectors and calibration

struct Vec3: Equatable, Codable {
    var x: Double, y: Double, z: Double
    init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    init(_ a: [Double]) { self.init(a[0], a[1], a[2]) }
    static let zero = Vec3(0, 0, 0)

    static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func * (a: Vec3, s: Double) -> Vec3 { Vec3(a.x * s, a.y * s, a.z * s) }
    func dot(_ b: Vec3) -> Double { x * b.x + y * b.y + z * b.z }
    func cross(_ b: Vec3) -> Vec3 { Vec3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
    var length: Double { dot(self).squareRoot() }
    var normalized: Vec3 {
        let n = length
        return n > 0 ? Vec3(x / n, y / n, z / n) : .zero
    }
}

struct MountCalibration: Codable, Equatable {
    var level: Vec3     // gravity direction with the bike level (device frame)
    var axis: Vec3      // pitch axis, unit
    var sign: Double    // +1 or -1: gyro sign that makes front-up positive
    var date: Date
}

enum CalibrationError: Error, Equatable {
    case tilt, gyro, axis
    var message: String {
        switch self {
        case .tilt: return "The front was not lifted far enough (at least 12 degrees)."
        case .gyro: return "The gyro saw no rotation. Lift the front again, a little slower."
        case .axis: return "The phone turned sideways while lifting. Lift straight up and try again."
        }
    }
}

enum MountMath {
    static let deg = 180.0 / Double.pi
    static let minTilt = 12.0
    static let minGyro = 4.0
    static let maxAxisError = 20.0

    static func tilt(_ a: Vec3, _ b: Vec3) -> Double {
        acos(max(-1.0, min(1.0, a.normalized.dot(b.normalized)))) * deg
    }

    /// Learns the pitch axis from the level gravity, the lifted gravity and the integrated gyro (degrees).
    static func learnAxis(level g0: Vec3, lifted gLift: Vec3, gyroIntegral: Vec3) -> Result<(axis: Vec3, sign: Double), CalibrationError> {
        let a = g0.normalized, b = gLift.normalized
        let tiltDeg = acos(max(-1.0, min(1.0, a.dot(b)))) * deg
        if tiltDeg < minTilt { return .failure(.tilt) }
        let axis = a.cross(b).normalized
        let about = gyroIntegral.dot(axis)
        if abs(about) < minGyro { return .failure(.gyro) }
        let gdir = gyroIntegral.normalized
        let err = acos(max(-1.0, min(1.0, abs(gdir.dot(axis))))) * deg
        if err > maxAxisError { return .failure(.axis) }
        return .success((axis: axis, sign: about > 0 ? 1.0 : -1.0))
    }

    /// Front-up angle of gravity g relative to level, about the learned axis (degrees).
    static func accelPitch(level g0: Vec3, axis: Vec3, gravity g: Vec3) -> Double {
        let a = g0.normalized, n = g.normalized
        return atan2(a.cross(n).dot(axis), a.dot(n)) * deg
    }

    static func pitchRate(axis: Vec3, sign: Double, omegaDeg: Vec3) -> Double {
        sign * omegaDeg.dot(axis)
    }

    static func lean(axis: Vec3, gravity g: Vec3) -> Double {
        let n = g.normalized
        return asin(max(0.0, min(1.0, abs(n.dot(axis))))) * deg
    }
}

// MARK: - Safety

enum SafetyVerdict: Equatable {
    case ok
    case zero              // send level 0 this tick
    case latch(String)     // level 0 until a new ARM tap
}

/// No motion event for 100 ms: level 0. For 300 ms, pitch outside -20...60, or lean over 50 degrees for 0.4 s:
/// latch at level 0 until the rider arms again.
struct SafetyMonitor {
    static let stallZero = 0.10
    static let stallLatch = 0.30
    static let leanLimit = 50.0
    static let leanHold = 0.4
    static let pitchMin = -20.0
    static let pitchMax = 60.0
    private var leanSince: Double? = nil

    mutating func reset() { leanSince = nil }

    mutating func evaluate(now: Double, lastMotion: Double, pitch: Double, lean: Double) -> SafetyVerdict {
        let age = now - lastMotion
        if age > Self.stallLatch { return .latch("motion sensor stalled") }
        if pitch < Self.pitchMin || pitch > Self.pitchMax { return .latch("pitch out of range") }
        if lean > Self.leanLimit {
            if leanSince == nil { leanSince = now }
            if let since = leanSince, now - since >= Self.leanHold { return .latch("bike on its side") }
        } else {
            leanSince = nil
        }
        if age > Self.stallZero { return .zero }
        return .ok
    }
}

// MARK: - Arming

struct ArmingInputs {
    var signedIn: Bool
    var versionOK: Bool
    var calibrated: Bool
    var screenAwake: Bool
    var foreground: Bool
    var steadyLevelSeconds: Double   // how long pitch has been within 8 degrees and |rate| < 5 deg/s
    var motionHz: Double
    var medianAckMs: Double?
}

enum Arming {
    static let steadyNeeded = 1.0
    static let minMotionHz = 50.0
    static let maxMedianAckMs = 80.0
    static let levelTolerance = 8.0
    static let rateTolerance = 5.0

    /// Reasons arming is refused; empty means the rider may arm.
    static func blockers(_ i: ArmingInputs) -> [String] {
        var out: [String] = []
        if !i.signedIn { out.append("Not connected and signed in to the bike.") }
        if !i.versionOK { out.append("Controller firmware r340 is not confirmed.") }
        if !i.calibrated { out.append("Calibrate the phone mount first.") }
        if !i.foreground { out.append("The app must be in front.") }
        if !i.screenAwake { out.append("Screen keep-awake is not active.") }
        if i.motionHz < minMotionHz { out.append("Motion sensor too slow (\(Int(i.motionHz)) Hz, needs 50).") }
        if let m = i.medianAckMs {
            if m >= maxMedianAckMs { out.append("Bluetooth too slow (median \(Int(m)) ms, needs under 80).") }
        } else {
            out.append("Bluetooth link not measured yet.")
        }
        if i.steadyLevelSeconds < steadyNeeded { out.append("Hold the bike level and still for 1 s.") }
        return out
    }
}

enum Stats {
    static func median(_ xs: [Double]) -> Double? {
        if xs.isEmpty { return nil }
        let s = xs.sorted()
        let n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2.0
    }
}
