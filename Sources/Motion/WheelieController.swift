import Foundation
import CoreMotion

// r340 wheelie assist, runtime half. Runs entirely on the BikeLink queue: CoreMotion samples, the 50 ms write
// loop and link callbacks are serialised there, so there is no shared-state race between them.
//
// Stop semantics (wheelie_design.md 4.3, "Faults"):
//   STOP, app leaves the foreground, assist changed on the bike: send byte 0 for 0.3 s ("assist off").
//     r340 locks if the throttle is open and returns to plain +4 only after the throttle is closed.
//   Sensor stall > 0.3 s, pitch outside -20..60, lean > 50 degrees for 0.4 s: keep the heartbeat at level 0
//     (no power) until the rider taps STOP or arms again.
//   Sensor gap > 0.1 s: level 0 for that tick.
//   Write pending > 250 ms or 3 failed writes, Bluetooth drop: stop sending; r340 fades from 0.35 s and locks.
// The app never sends byte 0 or 1 as a way to give power back while armed.

enum WheelieMode: Equatable {
    case idle
    case armed
    case holdZero(String)
    case stopping(String)
    case linkLost(String)

    var isActive: Bool {
        switch self {
        case .armed, .holdZero, .stopping: return true
        default: return false
        }
    }
    var label: String {
        switch self {
        case .idle: return "Disarmed"
        case .armed: return "ARMED"
        case let .holdZero(r): return "NO POWER: \(r)"
        case let .stopping(r): return "Stopping: \(r)"
        case let .linkLost(r): return "LINK: \(r)"
        }
    }
}

struct WheelieSnapshot: Equatable {
    var mode: WheelieMode = .idle
    var motionRunning = false
    var calibrationStep: String? = nil
    var calibrationDate: Date? = nil
    var pitch = 0.0
    var rate = 0.0
    var lean = 0.0
    var level = 0
    var code: Int? = nil
    var power = 0.0
    var blockers: [String] = []
    var motionHz = 0.0
    var medianAckMs: Double? = nil
    var sent = 0
    var failed = 0
    var lastStop: String? = nil
}

final class WheelieController {
    private let link: BikeLink
    private var queue: DispatchQueue { link.queue }

    /// Main-queue sink for UI snapshots.
    var onSnapshot: ((WheelieSnapshot) -> Void)?

    // Inputs from the app (queue-confined)
    private var settings = WheelieSettings()
    private var versionOK = false
    private var screenAwake = false
    private var foreground = true

    // Motion
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private var motionRunning = false
    private var lastSampleT: Double? = nil
    /// Arrival time (systemUptime) of the latest motion sample: used for stall detection.
    private var lastMotion = 0.0
    private var sampleTimes: [Double] = []
    private var filter = PitchFilter()
    private var lean = 0.0
    private var steadySince: Double? = nil
    private var calibration: MountCalibration?

    private enum CalStep {
        case inactive
        case level(start: Double, sum: Vec3, n: Int)
        case lift(start: Double, gyro: Vec3, tiltSince: Double?)
    }
    private var cal: CalStep = .inactive
    private var calMessage: String? = nil

    // Control loop
    private var mode: WheelieMode = .idle
    private var law = ControlLaw(settings: WheelieSettings())
    private var encoder = CodeEncoder()
    private var safety = SafetyMonitor()
    private var timer: DispatchSourceTimer?
    private var armedAt = 0.0
    private var level = 0
    private var lastCode: Int? = nil
    private var writeSince: Double? = nil
    private var failures = 0
    private var sent = 0
    private var failedTotal = 0
    private var stopUntil = 0.0
    private var stopAssist = 4
    private var lastStop: String? = nil
    private var lastPublish = 0.0

    // Ride log of the assist: t, pitch, rate, level, code, ack ms
    private struct LogRow { let t: Double; let pitch: Double; let rate: Double; let level: Int; let code: Int; let ackMs: Double; let ok: Bool }
    private var rows: [LogRow] = []

    private static let calKey = "wheelie.calibration"

    init(link: BikeLink) {
        self.link = link
        motionQueue.maxConcurrentOperationCount = 1
        motionQueue.underlyingQueue = link.queue
        if let d = UserDefaults.standard.data(forKey: Self.calKey),
           let c = try? JSONDecoder().decode(MountCalibration.self, from: d) {
            calibration = c
        }
    }

    // MARK: - Inputs (any thread)

    func update(settings s: WheelieSettings) { queue.async { self.settings = s.clamped() } }
    func setVersionOK(_ ok: Bool) { queue.async { self.versionOK = ok; self.publish(force: true) } }
    func setScreenAwake(_ on: Bool) { queue.async { self.screenAwake = on; self.publish(force: true) } }

    func setForeground(_ fg: Bool) {
        queue.async {
            self.foreground = fg
            if !fg, self.mode == .armed || self.isHold { self.stopOnQueue("app left the foreground", assist: 4) }
            self.publish(force: true)
        }
    }

    func startMotion() { queue.async { self.startMotionOnQueue() } }

    func stopMotion() {
        queue.async {
            if self.mode == .armed || self.isHold { self.stopOnQueue("left the wheelie screen", assist: 4) }
            self.motion.stopDeviceMotionUpdates()
            self.motionRunning = false
            self.publish(force: true)
        }
    }

    func beginCalibration() {
        queue.async {
            guard !self.mode.isActive else { return }
            self.startMotionOnQueue()
            self.calibration = nil
            UserDefaults.standard.removeObject(forKey: WheelieController.calKey)
            self.cal = .level(start: -1, sum: .zero, n: 0)
            self.calMessage = "Step 1: bike upright and level. Hold still..."
            self.publish(force: true)
        }
    }

    func arm() { queue.async { self.armOnQueue() } }
    func stop(_ reason: String) { queue.async { self.stopOnQueue(reason, assist: 4) } }

    /// Writes the assist log as CSV to a temporary file. done runs on the main queue.
    func exportLog(_ done: @escaping (URL?) -> Void) {
        queue.async {
            var csv = "t_s,pitch_deg,rate_dps,level,code,ack_ms,ok\n"
            let t0 = self.rows.first?.t ?? 0
            for r in self.rows {
                csv += String(format: "%.3f,%.2f,%.1f,%d,%d,%.1f,%d\n", r.t - t0, r.pitch, r.rate, r.level, r.code, r.ackMs, r.ok ? 1 : 0)
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("wheelie-log.csv")
            let ok = (try? csv.write(to: url, atomically: true, encoding: .utf8)) != nil
            DispatchQueue.main.async { done(ok ? url : nil) }
        }
    }

    // MARK: - Link hooks (called on the queue by BikeLink)

    func linkDropped() {
        switch mode {
        case .armed, .holdZero:
            enterLinkLost("Bluetooth connection lost")
        case .stopping:
            finishStop()
        default:
            break
        }
    }

    func bikeRecord(_ r: TelemetryRecord) {
        guard case let .state(assist, _, _) = r else { return }
        // The rider pressed the assist button on the bike while the phone was holding +4: treat it as a stop.
        if mode == .armed || isHold, assist != 4, now() - armedAt > 1.0 {
            stopOnQueue("assist changed on the bike", assist: assist)
        }
    }

    // MARK: - Motion

    private var isHold: Bool { if case .holdZero = mode { return true } else { return false } }
    private func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func startMotionOnQueue() {
        guard !motionRunning else { return }
        guard motion.isDeviceMotionAvailable else {
            calMessage = "This phone has no motion sensor"
            publish(force: true)
            return
        }
        motion.deviceMotionUpdateInterval = 1.0 / 100.0
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] m, _ in
            guard let self = self, let m = m else { return }
            self.onMotion(m)
        }
        motionRunning = true
        lastSampleT = nil
        publish(force: true)
    }

    private func onMotion(_ m: CMDeviceMotion) {
        let t = m.timestamp
        let dt = lastSampleT.map { t - $0 } ?? 0
        lastSampleT = t
        lastMotion = now()
        sampleTimes.append(t)
        if sampleTimes.count > 300 { sampleTimes.removeFirst(sampleTimes.count - 300) }

        let k = 180.0 / Double.pi
        let omega = Vec3(m.rotationRate.x * k, m.rotationRate.y * k, m.rotationRate.z * k)
        let grav = Vec3(m.gravity.x, m.gravity.y, m.gravity.z)
        let acc = grav + Vec3(m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z)

        stepCalibration(t: t, dt: dt, omega: omega, grav: grav)

        if let c = calibration, case .inactive = cal {
            let rate = MountMath.pitchRate(axis: c.axis, sign: c.sign, omegaDeg: omega)
            let accAngle = MountMath.accelPitch(level: c.level, axis: c.axis, gravity: acc)
            filter.update(dt: dt, rawRate: rate, accelAngle: accAngle)
            lean = MountMath.lean(axis: c.axis, gravity: grav)
            if abs(filter.pitch) < Arming.levelTolerance && abs(filter.rate) < Arming.rateTolerance {
                if steadySince == nil { steadySince = lastMotion }
            } else {
                steadySince = nil
            }
        }
        publish(force: false)
    }

    private func stepCalibration(t: Double, dt: Double, omega: Vec3, grav: Vec3) {
        switch cal {
        case .inactive:
            return
        case let .level(start0, sum, n):
            let start = start0 < 0 ? t : start0
            if omega.length > 20 {
                cal = .level(start: t, sum: .zero, n: 0)
                calMessage = "Step 1: hold the bike still and level..."
                return
            }
            let s = sum + grav
            if t - start > 0.6 && n + 1 > 5 {
                let g0 = s.normalized
                pendingLevel = g0
                cal = .lift(start: t, gyro: .zero, tiltSince: nil)
                calMessage = "Step 2: lift the front wheel about a hand's height and hold it..."
            } else {
                cal = .level(start: start, sum: s, n: n + 1)
            }
        case let .lift(start, gyro, tiltSince):
            guard let g0 = pendingLevel else { cal = .inactive; return }
            let g = gyro + omega * (dt > 0 && dt < 0.5 ? dt : 0)
            if t - start > 20 {
                cal = .inactive
                calMessage = "Calibration timed out. Tap Calibrate to try again."
                return
            }
            let tilt = MountMath.tilt(g0, grav)
            var since = tiltSince
            if tilt >= MountMath.minTilt {
                if since == nil { since = t }
            } else {
                since = nil
            }
            if let s = since, t - s > 0.4 {
                switch MountMath.learnAxis(level: g0, lifted: grav, gyroIntegral: g) {
                case let .success(l):
                    let c = MountCalibration(level: g0, axis: l.axis, sign: l.sign, date: Date())
                    calibration = c
                    if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: Self.calKey) }
                    filter.reset(pitch: MountMath.accelPitch(level: g0, axis: l.axis, gravity: grav))
                    steadySince = nil
                    calMessage = "Calibrated. Set the front down."
                case let .failure(e):
                    calMessage = e.message + " Tap Calibrate to try again."
                }
                cal = .inactive
                pendingLevel = nil
                return
            }
            cal = .lift(start: start, gyro: g, tiltSince: since)
        }
    }
    private var pendingLevel: Vec3? = nil

    private var motionHz: Double {
        guard let last = sampleTimes.last, now() - lastMotion < 0.5 else { return 0 }
        let recent = sampleTimes.filter { last - $0 <= 1.0 }
        guard let first = recent.first, last > first else { return 0 }
        return Double(recent.count - 1) / (last - first)
    }

    // MARK: - Arming and loop

    private func inputs() -> ArmingInputs {
        let steady = steadySince.map { now() - $0 } ?? 0
        let fresh = now() - lastMotion < 0.2
        var calibrating = true
        if case .inactive = cal { calibrating = false }
        return ArmingInputs(signedIn: link.isReady, versionOK: versionOK, calibrated: calibration != nil && !calibrating,
                            screenAwake: screenAwake, foreground: foreground,
                            steadyLevelSeconds: fresh ? steady : 0, motionHz: motionHz,
                            medianAckMs: link.medianAckMs)
    }

    private func armOnQueue() {
        let blockers = Arming.blockers(inputs())
        guard blockers.isEmpty else {
            publish(force: true)
            return
        }
        law = ControlLaw(settings: settings)
        law.reset()
        encoder.reset()
        safety.reset()
        failures = 0
        writeSince = nil
        lastCode = nil
        armedAt = now()
        mode = .armed
        link.wheelieActive = true
        lastStop = nil
        startTimer()
        publish(force: true)
    }

    private func stopOnQueue(_ reason: String, assist: Int) {
        switch mode {
        case .idle, .stopping:
            return
        case .linkLost:
            guard link.isReady else { return }
        default:
            break
        }
        mode = .stopping(reason)
        stopAssist = (0...4).contains(assist) ? assist : 4
        stopUntil = now() + 0.30
        lastStop = reason
        link.wheelieActive = true
        startTimer()
        tick()
        publish(force: true)
    }

    private func finishStop() {
        mode = .idle
        link.noteRestingMode(0)
        link.wheelieActive = false
        stopTimer()
        publish(force: true)
    }

    private func enterLinkLost(_ reason: String) {
        mode = .linkLost(reason)
        lastStop = reason
        link.wheelieActive = false
        stopTimer()
        publish(force: true)
    }

    private func startTimer() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now() + 0.05, repeating: 0.05, leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let t = now()
        switch mode {
        case .idle, .linkLost:
            stopTimer()
            return
        case .stopping:
            if t >= stopUntil {
                finishStop()
                return
            }
            if writeSince != nil || !link.isIdle { return }
            send(code: 0, assist: stopAssist, level: 0)
            return
        case .armed, .holdZero:
            break
        }

        var lvl = 0
        if mode == .armed {
            if calibration == nil {
                mode = .holdZero("not calibrated")
            } else {
                switch safety.evaluate(now: t, lastMotion: lastMotion, pitch: filter.pitch, lean: lean) {
                case .ok:
                    lvl = law.step(t: t, pitch: filter.pitch, rate: filter.rate)
                case .zero:
                    lvl = 0
                case let .latch(reason):
                    mode = .holdZero(reason)
                    lastStop = reason
                    lvl = 0
                }
            }
        }
        level = lvl

        if !link.isReady {
            enterLinkLost("Bluetooth connection lost")
            return
        }
        if let since = writeSince {
            if t - since > 0.25 { enterLinkLost("a write took longer than 250 ms") }
            return  // never queue: skip this tick
        }
        if !link.isIdle { return }
        let code = encoder.next(t: t, level: lvl)
        send(code: code, assist: 4, level: lvl)
        publish(force: false)
    }

    private func send(code: Int, assist: Int, level lvl: Int) {
        let t = now()
        writeSince = t
        lastCode = code
        let pitch = filter.pitch, rate = filter.rate
        let state = ControlState(light: link.control.light, assist: assist, mode: code)
        link.writeControl(state) { [weak self] ok, ms in
            guard let self = self else { return }
            self.writeSince = nil
            self.rows.append(LogRow(t: t, pitch: pitch, rate: rate, level: lvl, code: code, ackMs: ms, ok: ok))
            if self.rows.count > 72_000 { self.rows.removeFirst(12_000) }
            if ok {
                self.sent += 1
                self.failures = 0
            } else {
                self.failedTotal += 1
                self.failures += 1
                if self.failures >= 3, self.mode == .armed || self.isHold {
                    self.enterLinkLost("3 writes failed")
                }
            }
        }
    }

    // MARK: - Publishing

    private func publish(force: Bool) {
        let t = now()
        if !force && t - lastPublish < 1.0 / 15.0 { return }
        lastPublish = t
        var s = WheelieSnapshot()
        s.mode = mode
        s.motionRunning = motionRunning
        s.calibrationStep = calMessage
        s.calibrationDate = calibration?.date
        s.pitch = filter.pitch
        s.rate = filter.rate
        s.lean = lean
        s.level = level
        s.code = lastCode
        s.power = Double(level) / 8.0
        s.blockers = mode.isActive ? [] : Arming.blockers(inputs())
        s.motionHz = motionHz
        s.medianAckMs = link.medianAckMs
        s.sent = sent
        s.failed = failedTotal
        s.lastStop = lastStop
        if !mode.isActive, calibration != nil {
            // Preview: what the law would ask for right now, without touching the armed law's state.
            var preview = ControlLaw(settings: settings)
            let k = preview.step(t: t, pitch: filter.pitch, rate: filter.rate)
            s.level = k
            s.power = Double(k) / 8.0
            s.code = nil
        }
        let sink = onSnapshot
        DispatchQueue.main.async { sink?(s) }
    }
}
