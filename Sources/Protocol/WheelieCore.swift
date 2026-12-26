import Foundation

// r341 wheelie assist, phone side: pitch filter, control law, code sender, calibration, arming checks.
// A port of the reference page wheelie-assist.html (blocks wz-enc and wz-ctl), operation by operation.
// Pure logic, nothing beyond Foundation. Python twin: reference/protocol_ref.py.
// reference/page_trace.json holds what the page's own code answers; the tests check both ports against it.
// Times in the law and the code sender are milliseconds, as in the page.

// MARK: - Settings

struct WheelieSettings: Codable, Equatable {
    /// No +4 power at and above this front wheel angle, degrees.
    var limitDeg: Int = 10
    /// Highest power the assist allows, in eighths of full +4 power: 4 is 50 %, 8 is 100 %.
    var maxEighths: Int = 4

    static let limitRange: ClosedRange<Int> = 6...34
    static let limitStep = 2
    static let maxChoices = [4, 5, 6, 7, 8]
    /// Percent of full +4 power per level, as the page shows it.
    static let percent = [0, 12, 25, 38, 50, 62, 75, 88, 100]

    var maxPercent: Int { Self.percent[min(max(maxEighths, 0), 8)] }

    /// Stored values that the screens do not offer fall back to the first-ride settings.
    func validated() -> WheelieSettings {
        let ok = Self.limitRange.contains(limitDeg) && limitDeg % Self.limitStep == 0 && Self.maxChoices.contains(maxEighths)
        return ok ? self : WheelieSettings()
    }
}

// MARK: - Pitch filter

/// Angle = integral of the gyro rate about the calibrated axis, plus an accelerometer trim of
/// (accelerometer angle - angle) / 1 s limited to 1.5 deg/s. Rate for the control law: 50 ms low-pass.
struct PitchFilter {
    static let tauRate = 0.05
    static let trimTau = 1.0
    static let trimMax = 1.5
    private(set) var pitch = 0.0
    private(set) var rate = 0.0

    mutating func reset(pitch: Double) {
        self.pitch = pitch
        rate = 0
    }

    mutating func update(dt: Double, rawRate: Double, accelAngle: Double) {
        guard dt > 0, dt < 0.5 else { return }
        rate += dt / (Self.tauRate + dt) * (rawRate - rate)
        let trim = max(-Self.trimMax, min(Self.trimMax, (accelAngle - pitch) / Self.trimTau))
        pitch += (rawRate + trim) * dt
    }
}

// MARK: - Level rule

enum LevelRule {
    static let maxLevel = 8

    /// Power command 0...1 to a level 0...8. Falls at once (rounded down). A rise needs c * 8 >= previous + 1.35;
    /// with a full margin it goes straight to the top level for the max power.
    static func level(_ command: Double, previous: Int?, full: Bool) -> Int {
        var c = command
        if !(c > 0) { c = 0 }   // also catches NaN
        if c > 1 { c = 1 }
        let x = c * Double(maxLevel)
        let floorX = Int(x.rounded(.down))
        guard let prev = previous, prev >= 0 else { return min(maxLevel, floorX) }
        if floorX < prev { return floorX }
        if full && floorX > prev { return min(maxLevel, floorX) }
        if x >= Double(prev) + 1.35 { return min(maxLevel, Int((x - 0.35).rounded(.down))) }
        return min(maxLevel, prev)
    }
}

// MARK: - Control law

struct LawResult: Equatable {
    var level: Int
    var reason: String
    /// The phone lies on its side: stop the assist (send byte 0).
    var stop: Bool
}

/// Zero at and above the limit. Below it, power fades over 12 degrees, judged by where the front will be 0.30 s
/// ahead while rising and 0.15 s ahead while falling. At limit + 6 degrees it latches off until the front has been
/// under 8 degrees for 0.3 s.
struct ControlLaw {
    static let band = 12.0
    static let lookUp = 0.30
    static let lookDown = 0.15
    static let hard = 6.0
    static let rearmBelow = 8.0
    static let rearmMs = 300.0
    static let riseMs = 500.0
    static let stallMs = 100.0
    static let lostMs = 300.0
    static let pitchMin = -20.0
    static let pitchMax = 60.0
    static let sideDeg = 50.0
    static let sideMs = 400.0

    let limit: Double
    let maxEighths: Int
    private(set) var level: Int? = nil
    private(set) var latched = false
    /// Motion data lost or angle out of range. Power stays at zero until a new ARM.
    private(set) var fault = false
    private(set) var faultReason = ""
    private var full = false
    private var lowSince: Double? = nil
    private var sideSince: Double? = nil
    private var riseSince: Double? = nil

    init(limit: Double, maxEighths: Int) {
        self.limit = limit
        self.maxEighths = maxEighths
    }

    init(settings: WheelieSettings) {
        self.init(limit: Double(settings.limitDeg), maxEighths: settings.maxEighths)
    }

    /// Power command 0...1 from pitch and rate.
    mutating func command(pitch: Double, rate: Double, now: Double) -> Double {
        let look = rate > 0 ? Self.lookUp : Self.lookDown
        let predicted = pitch + look * rate
        let margin = (limit - predicted) / Self.band
        var x = max(0.0, min(1.0, margin)) * (Double(maxEighths) / 8.0)
        full = margin >= 1
        if pitch >= limit {
            x = 0
            full = false
        }
        if pitch >= limit + Self.hard { latched = true }
        if latched {
            if pitch < Self.rearmBelow {
                let since = lowSince ?? now
                lowSince = since
                if now - since >= Self.rearmMs {
                    latched = false
                    lowSince = nil
                }
            } else {
                lowSince = nil
            }
            if latched {
                x = 0
                full = false
            }
        }
        return x
    }

    /// The level rule plus a timed rise: once c * 8 >= level + 1 has held for 0.5 s, rise to c * 8 rounded down.
    private mutating func setLevel(_ x: Double, now: Double) -> Int {
        var k = LevelRule.level(x, previous: level, full: full)
        if let prev = level, k <= prev, x * 8 >= Double(prev) + 1 {
            let since = riseSince ?? now
            riseSince = since
            if now - since >= Self.riseMs {
                k = min(8, Int((x * 8).rounded(.down)))
                riseSince = nil
            }
        } else {
            riseSince = nil
        }
        level = k
        return k
    }

    private mutating func zero(_ reason: String, stop: Bool = false) -> LawResult {
        level = 0
        return LawResult(level: 0, reason: reason, stop: stop)
    }

    /// One evaluation, once per write slot. lastMotion is when the last motion sample arrived.
    mutating func step(now: Double, lastMotion: Double?, pitch: Double, rate: Double, lean: Double) -> LawResult {
        let gap = lastMotion.map { now - $0 } ?? Double.infinity
        if lean > Self.sideDeg && gap < Self.stallMs {
            let since = sideSince ?? now
            sideSince = since
            if now - since >= Self.sideMs { return zero("phone on its side", stop: true) }
        } else {
            sideSince = nil
        }
        if fault {
            riseSince = nil
            return zero(faultReason)
        }
        if gap >= Self.lostMs {
            fault = true
            faultReason = "motion sensor stopped"
            return zero(faultReason)
        }
        if !(pitch >= Self.pitchMin && pitch <= Self.pitchMax) {   // also catches NaN
            fault = true
            faultReason = "angle out of range"
            return zero(faultReason)
        }
        if gap >= Self.stallMs {
            riseSince = nil
            return zero("motion sensor late")
        }
        let x = command(pitch: pitch, rate: rate, now: now)
        let k = setLevel(x, now: now)
        return LawResult(level: k, reason: latched ? "over the limit" : "", stop: false)
    }

    /// The level shown while not armed: same law and level rule, without the fault checks.
    mutating func preview(pitch: Double, rate: Double, now: Double) -> Int {
        let x = command(pitch: pitch, rate: rate, now: now)
        return setLevel(x, now: now)
    }

    /// Percent of full +4 power on level ground, standing still, for these settings.
    static func groundPercent(_ settings: WheelieSettings) -> Int {
        var law = ControlLaw(settings: settings)
        return WheelieSettings.percent[law.preview(pitch: 0, rate: 0, now: 0)]
    }
}

// MARK: - Code sender

/// Level k (0...8) is sent as the codes k+2 and k+3, alternating. The controller takes the lower of the last two
/// different codes, so a lost or repeated code never raises power. A write starts at most every 50 ms and never while
/// one is pending; each code is held for at least 150 ms; after a level change the lower code goes first. A fall goes
/// out in the next free slot, a rise waits for the hold. 0 means assist off and is never sent from here; 1 is the
/// display's own start-up value and is never sent at all.
struct CodeSender {
    static let slotMs = 50.0
    static let holdMs = 150.0
    static let off = 0

    private struct Undo {
        let level: Int?
        let code: Int?
        let since: Double
    }

    private(set) var level: Int? = nil
    private(set) var code: Int? = nil
    /// When the latest write started.
    private(set) var last = -1e12
    private(set) var pending = false
    private var since = -1e12
    private var undo: Undo? = nil

    func ready(now: Double) -> Bool { !pending && now - last >= Self.slotMs }

    /// The code to write now, or nil when no write may start.
    mutating func next(level wanted: Int, now: Double) -> Int? {
        guard ready(now: now) else { return nil }
        let k = min(max(wanted, 0), LevelRule.maxLevel)
        let low = k + 2, high = k + 3
        var newCode = low
        var newLevel = k
        if let held = code, let sent = level, k >= sent {
            newCode = held
            newLevel = sent
            if now - since >= Self.holdMs {
                newCode = held == low ? high : low
                newLevel = k
            }
        }
        undo = Undo(level: level, code: code, since: since)
        if newCode != code { since = now }
        level = newLevel
        code = newCode
        last = now
        pending = true
        return newCode
    }

    mutating func acknowledged() {
        pending = false
        undo = nil
    }

    /// The display never got this write, so forget it.
    mutating func failed() {
        if let u = undo {
            level = u.level
            code = u.code
            since = u.since
            undo = nil
        }
        pending = false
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

/// One motion sample of the calibration lift. acceleration includes gravity; omega is in deg/s.
struct LiftSample {
    var acceleration: Vec3
    var omega: Vec3
    var dt: Double
}

struct MountCalibration: Equatable {
    var level: Vec3        // gravity direction with the bike level (device frame)
    var axis: Vec3         // pitch axis, unit
    var sign: Double       // +1 or -1: gyro sign that makes front-up positive
    var lift: Double       // angle of the calibration lift, degrees
    var axisError: Double  // disagreement of the gravity and gyro axes, degrees
    var pitch: Double      // filter angle at the end of the lift, degrees
    var date: Date
}

enum CalibrationError: Error, Equatable {
    case tilt, gyro, axis, scale, negative
    var message: String {
        switch self {
        case .tilt: return "The front was not lifted far enough."
        case .gyro: return "The gyro saw no turn."
        case .axis: return "The phone turned sideways during the lift. Lift the front straight up."
        case .scale: return "The gyro and the tilt sensor disagree on the size of the lift. Check that the phone is tight in its mount."
        case .negative: return "The lift read as front-down. Start with both wheels on the ground and lift the front."
        }
    }
}

enum MountMath {
    static let deg = 180.0 / Double.pi
    /// How far the front must be up before the lift is judged.
    static let liftTilt = 12.0
    static let minTilt = 6.0
    static let minGyro = 6.0
    static let maxAxisError = 20.0
    static let scaleRange: ClosedRange<Double> = 0.5...2.0

    static func tilt(_ a: Vec3, _ b: Vec3) -> Double {
        acos(max(-1.0, min(1.0, a.normalized.dot(b.normalized)))) * deg
    }

    /// Learns how the phone is mounted from gravity at rest, gravity with the front up, the gyro integrated over the
    /// lift (degrees) and the lift's samples, which are replayed through the real filter.
    static func calibrate(level g0: Vec3, lifted g1: Vec3, gyro: Vec3, samples: [LiftSample],
                          date: Date = Date()) -> Result<MountCalibration, CalibrationError> {
        let a = g0.normalized, b = g1.normalized
        guard tilt(a, b) >= minTilt else { return .failure(.tilt) }
        let axis = a.cross(b).normalized
        let turned = gyro.length
        guard turned >= minGyro else { return .failure(.gyro) }
        let about = gyro.dot(axis)
        let err = acos(max(0.0, min(1.0, abs(about / turned)))) * deg
        guard err <= maxAxisError else { return .failure(.axis) }
        let sign = about >= 0 ? 1.0 : -1.0
        let lift = accelPitch(level: a, axis: axis, acceleration: b)
        guard scaleRange.contains(abs(about) / lift) else { return .failure(.scale) }
        var filter = PitchFilter()
        for s in samples {
            filter.update(dt: s.dt, rawRate: pitchRate(axis: axis, sign: sign, omegaDeg: s.omega),
                          accelAngle: accelPitch(level: a, axis: axis, acceleration: s.acceleration))
        }
        if !samples.isEmpty && !(filter.pitch > 0) { return .failure(.negative) }
        return .success(MountCalibration(level: a, axis: axis, sign: sign, lift: lift, axisError: err,
                                         pitch: samples.isEmpty ? lift : filter.pitch, date: date))
    }

    /// Front-up angle of the measured acceleration relative to level, about the learned axis (degrees).
    static func accelPitch(level g0: Vec3, axis: Vec3, acceleration g: Vec3) -> Double {
        let a = g0.normalized, n = g.normalized
        return atan2(a.cross(n).dot(axis), a.dot(n)) * deg
    }

    static func pitchRate(axis: Vec3, sign: Double, omegaDeg: Vec3) -> Double {
        sign * omegaDeg.dot(axis)
    }

    static func lean(axis: Vec3, gravity g: Vec3) -> Double {
        asin(max(0.0, min(1.0, abs(g.normalized.dot(axis))))) * deg
    }
}

// MARK: - Arming

struct ArmingInputs {
    var signedIn: Bool
    var versionOK: Bool
    var calibrated: Bool
    var screenAwake: Bool
    var foreground: Bool
    var motionFresh: Bool            // a motion sample arrived within the last 100 ms
    var steadyLevelMs: Double        // how long pitch has been within 8 degrees and the rate under 5 deg/s
    var motionHz: Double
    var medianAckMs: Double?
    var levelWriteOpen: Bool         // the last level write has no answer yet, so it could still reach the bike
}

enum Arming {
    static let steadyNeededMs = 1000.0
    static let minMotionHz = 50.0
    static let maxMedianAckMs = 80.0
    static let levelTolerance = 8.0
    static let rateTolerance = 5.0

    static func isSteady(pitch: Double, rate: Double) -> Bool {
        abs(pitch) <= levelTolerance && abs(rate) < rateTolerance
    }

    /// Reasons arming is refused; empty means the rider may arm.
    static func blockers(_ i: ArmingInputs) -> [String] {
        var out: [String] = []
        if !i.signedIn { out.append("Not connected and signed in to the bike.") }
        if !i.versionOK { out.append("Controller firmware r341, r345 or r346 is not confirmed.") }
        if !i.calibrated { out.append("Calibrate first, with the phone in its mount.") }
        if !i.foreground { out.append("The app must be in front.") }
        if !i.screenAwake { out.append("The screen is not being kept on.") }
        if !i.motionFresh || i.motionHz < minMotionHz { out.append("The motion sensor is not running fast enough.") }
        if let m = i.medianAckMs {
            if m >= maxMedianAckMs { out.append("Bluetooth is slow: writes take \(Int(m)) ms, the limit is 80.") }
        } else {
            out.append("Bluetooth write time not measured yet.")
        }
        if i.levelWriteOpen { out.append("The bike has not confirmed the last level change. If this stays, reconnect on the Ride tab.") }
        if !i.motionFresh || i.steadyLevelMs < steadyNeededMs { out.append("Front down and still for 1 second.") }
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
