import Foundation
import CoreMotion

// r341 wheelie assist, runtime half. Follows the reference page wheelie-assist.html. Everything runs on the BikeLink
// queue: motion samples, the write loop and link callbacks are serialised there, so they cannot race.
//
// No write from here touches the assist level. The rider puts the bike at +4 on its display.
// The app cannot see the throttle. The controller starts limiting +4 only after the throttle has been closed for
// 0.2 s without pedalling, so no text here may state the limit, or its loss of power, as a fact.
//
//   STOP, app leaves the front, phone on its side for 0.4 s: send byte 0 ("off") until the bike has it.
//   No motion data for 0.1 s: level 0. For 0.3 s, or angle outside -20...60: level 0 until STOP and a new ARM.
//   A write pending over 250 ms, 3 failed writes, Bluetooth drop: stop sending; the controller fades and locks.

enum WheelieMode: Equatable {
    case idle
    case armed
    case faulted(String)
    case stopping(String)
    case linkLost(String)

    var isActive: Bool {
        switch self {
        case .armed, .faulted, .stopping: return true
        case .idle, .linkLost: return false
        }
    }
    /// The app is sending level codes.
    var isArmed: Bool {
        switch self {
        case .armed, .faulted: return true
        case .idle, .stopping, .linkLost: return false
        }
    }
    var label: String {
        switch self {
        case .idle: return "Not armed"
        case .armed: return "ARMED"
        case .faulted: return "ARMED, sensor fault"
        case .stopping: return "Stopping"
        case .linkLost: return "LINK problem"
        }
    }
}

struct WheelieSnapshot: Equatable {
    var mode: WheelieMode = .idle
    /// STOP can be sent: the bike is signed in, or the assist is running.
    var canStop = false
    var message: String? = nil
    var calibrationStep: String? = nil
    var calibrationDate: Date? = nil
    var pitch = 0.0
    var rate = 0.0
    var lean = 0.0
    /// Armed: the level last sent. Not armed: the preview. nil before calibration and before the first write.
    var level: Int? = nil
    var blockers: [String] = []
    var motionHz = 0.0
    var medianAckMs: Double? = nil
    var sent = 0
    var failed = 0
}

final class WheelieController {
    private let link: BikeLink
    private var queue: DispatchQueue { link.queue }

    /// UI snapshots, delivered on the main queue.
    var onSnapshot: ((WheelieSnapshot) -> Void)?

    // Inputs from the app
    private var settings = WheelieSettings()
    private var versionOK = false
    private var screenAwake = false
    private var foreground = true

    // Motion
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private var motionRunning = false
    private var lastSampleT: Double? = nil
    /// When the latest motion sample arrived (ms).
    private var lastMotionMs: Double? = nil
    private var sampleTimes: [Double] = []
    private var filter = PitchFilter()
    private var lean = 0.0
    private var steadySinceMs: Double? = nil
    private var calibration: MountCalibration?
    private var previewLaw = ControlLaw(settings: WheelieSettings())
    private var previewLevel: Int? = nil

    private enum CalStep {
        case inactive
        case level(start: Double, sum: Vec3, n: Int)
        case lift(start: Double, rest: Vec3, gyro: Vec3, tiltSince: Double?)
    }
    private var cal: CalStep = .inactive
    private var calMessage: String? = nil
    private var liftSamples: [LiftSample] = []
    /// A calibration belongs to one ride with the phone in one mount.
    private static let calibrationLife: TimeInterval = 2 * 3600

    // Write loop
    private var mode: WheelieMode = .idle
    private var law = ControlLaw(settings: WheelieSettings())
    private var sender = CodeSender()
    private var timer: DispatchSourceTimer?
    /// Goes up at every ARM; an acknowledgement from an earlier session is ignored.
    private var session = 0
    private var armedAtMs = 0.0
    private var failures = 0
    private var sent = 0
    private var failedTotal = 0
    private var message: String? = nil

    // STOP
    private static let stopHoldMs = 300.0
    private static let stopLateMs = 1000.0
    private static let stopGiveUpMs = 4000.0
    private var stopStartMs = 0.0
    private var stopWriteMs = -1e12
    private var stopDelivered = false

    private var lastPublishMs = 0.0

    private struct LogRow {
        let ms: Double
        let pitch: Double
        let rate: Double
        let level: Int
        let code: Int
        let ackMs: Double
        let ok: Bool
    }
    private var rows: [LogRow] = []

    init(link: BikeLink) {
        self.link = link
        motionQueue.maxConcurrentOperationCount = 1
        motionQueue.underlyingQueue = link.queue
    }

    // MARK: - Inputs (any thread)

    func update(settings new: WheelieSettings) {
        queue.async {
            self.settings = new.validated()
            self.previewLaw = ControlLaw(settings: self.settings)
            self.previewLevel = nil
            self.publish(force: true)
        }
    }

    func setVersionOK(_ ok: Bool) {
        queue.async {
            self.versionOK = ok
            if !ok && self.mode.isArmed { self.beginStop("the controller firmware is no longer confirmed") }
            self.publish(force: true)
        }
    }

    func setScreenAwake(_ on: Bool) {
        queue.async {
            self.screenAwake = on
            self.publish(force: true)
        }
    }

    func setForeground(_ front: Bool) {
        queue.async {
            self.foreground = front
            if front {
                self.dropOldCalibration()
            } else if self.mode.isArmed {
                self.beginStop("the app left the front")
            }
            self.publish(force: true)
        }
    }

    func startMotion() {
        queue.async {
            self.dropOldCalibration()
            self.startMotionOnQueue()
        }
    }

    /// The rider left the wheelie screen, where STOP is.
    func leaveScreen() {
        queue.async {
            if self.mode.isArmed { self.beginStop("you left the wheelie screen") }
            self.motion.stopDeviceMotionUpdates()
            self.motionRunning = false
            self.publish(force: true)
        }
    }

    func beginCalibration() {
        queue.async {
            guard !self.mode.isActive else { return }
            self.startMotionOnQueue()
            guard self.motionRunning else { return }
            self.calibration = nil
            self.previewLevel = nil
            self.steadySinceMs = nil
            self.cal = .level(start: -1, sum: .zero, n: 0)
            self.calMessage = "Hold still..."
            self.publish(force: true)
        }
    }

    func arm() { queue.async { self.armOnQueue() } }

    /// STOP: works armed or not, whenever the bike is signed in. "Off" is safe on any firmware.
    func stop() { queue.async { self.stopTapped() } }

    /// Writes the assist log as CSV to a temporary file. done runs on the main queue.
    func exportLog(_ done: @escaping (URL?) -> Void) {
        queue.async {
            var lines = ["ms,pitch_deg,rate_deg_s,level,code,write_ms,ok"]
            let t0 = self.rows.first?.ms ?? 0
            for r in self.rows {
                let motionPart = String(format: "%.0f,%.2f,%.1f", r.ms - t0, r.pitch, r.rate)
                let writePart = String(format: "%.0f", r.ackMs)
                lines.append("\(motionPart),\(r.level),\(r.code),\(writePart),\(r.ok ? 1 : 0)")
            }
            let csv = lines.joined(separator: "\n") + "\n"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("wheelie-log.csv")
            let ok = (try? csv.write(to: url, atomically: true, encoding: .utf8)) != nil
            DispatchQueue.main.async { done(ok ? url : nil) }
        }
    }

    // MARK: - Link hook (called on the queue by BikeLink)

    func linkDropped() {
        switch mode {
        case .armed, .faulted:
            enterLinkLost("the bike disconnected",
                          text: "Lost the bike while armed. Close the throttle. If the limit had started, +4 may give no throttle power until you reconnect and tap STOP, or turn the bike off and on. If it had not started, +4 is not limited.")
        case .stopping:
            finishStop(delivered: stopDelivered)
        case .idle, .linkLost:
            publish(force: true)
        }
    }

    // MARK: - Motion

    private func nowMs() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }

    private func dropOldCalibration() {
        guard !mode.isActive, let c = calibration, Date().timeIntervalSince(c.date) > Self.calibrationLife else { return }
        calibration = nil
        previewLevel = nil
        steadySinceMs = nil
        calMessage = "The last calibration is over 2 hours old. Calibrate again."
    }

    private func startMotionOnQueue() {
        guard !motionRunning else { return }
        guard motion.isDeviceMotionAvailable else {
            calMessage = "This phone has no motion sensor."
            publish(force: true)
            return
        }
        lastSampleT = nil
        motionRunning = true
        motion.deviceMotionUpdateInterval = 1.0 / 100.0
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] sample, _ in
            guard let self = self, let sample = sample else { return }
            self.onMotion(sample)
        }
        publish(force: true)
    }

    private func onMotion(_ m: CMDeviceMotion) {
        let t = m.timestamp
        let gap = lastSampleT.map { t - $0 }
        let dt = gap ?? 0
        lastSampleT = t
        let arrived = nowMs()
        lastMotionMs = arrived
        sampleTimes.append(t)
        if sampleTimes.count > 300 { sampleTimes.removeFirst(sampleTimes.count - 300) }

        let k = 180.0 / Double.pi
        let omega = Vec3(m.rotationRate.x * k, m.rotationRate.y * k, m.rotationRate.z * k)
        let gravity = Vec3(m.gravity.x, m.gravity.y, m.gravity.z)
        let user = Vec3(m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z)
        let acceleration = gravity + user

        if case .inactive = cal {
            if let c = calibration {
                follow(c, dt: dt, omega: omega, gravity: gravity, acceleration: acceleration, arrived: arrived)
            }
        } else {
            stepCalibration(t: t, dt: dt, omega: omega, gravity: gravity, acceleration: acceleration)
        }
        publish(force: false)
    }

    private func follow(_ c: MountCalibration, dt: Double, omega: Vec3, gravity: Vec3, acceleration: Vec3, arrived: Double) {
        if (dt <= 0 || dt >= 0.5) && !mode.isArmed {
            // Samples were off for a while (another screen, app in the background): start again from gravity.
            filter.reset(pitch: MountMath.accelPitch(level: c.level, axis: c.axis, acceleration: gravity))
            steadySinceMs = nil
        } else {
            filter.update(dt: dt, rawRate: MountMath.pitchRate(axis: c.axis, sign: c.sign, omegaDeg: omega),
                          accelAngle: MountMath.accelPitch(level: c.level, axis: c.axis, acceleration: acceleration))
        }
        lean = MountMath.lean(axis: c.axis, gravity: gravity)
        if Arming.isSteady(pitch: filter.pitch, rate: filter.rate) {
            if steadySinceMs == nil { steadySinceMs = arrived }
        } else {
            steadySinceMs = nil
        }
        if !mode.isArmed {
            previewLevel = previewLaw.preview(pitch: filter.pitch, rate: filter.rate, now: arrived)
        }
    }

    private func stepCalibration(t: Double, dt: Double, omega: Vec3, gravity: Vec3, acceleration: Vec3) {
        switch cal {
        case .inactive:
            return
        case let .level(start, sum, n):
            let spin = abs(omega.x) + abs(omega.y) + abs(omega.z)
            if start < 0 || spin > 15 {
                cal = .level(start: t, sum: .zero, n: 0)
                return
            }
            let total = sum + gravity
            if t - start >= 0.6 && n + 1 > 5 {
                liftSamples.removeAll()
                cal = .lift(start: t, rest: total.normalized, gyro: .zero, tiltSince: nil)
                calMessage = "Now lift the front wheel and hold it up..."
            } else {
                cal = .level(start: start, sum: total, n: n + 1)
            }
        case let .lift(start, rest, gyro, tiltSince):
            let step = dt > 0 && dt < 0.5 ? dt : 0
            let turned = gyro + omega * step
            liftSamples.append(LiftSample(acceleration: acceleration, omega: omega, dt: step))
            if t - start > 20 {
                endCalibration("No lift seen in 20 seconds. Tap Calibrate to try again.")
                return
            }
            guard MountMath.tilt(rest, gravity) >= MountMath.liftTilt else {
                cal = .lift(start: start, rest: rest, gyro: turned, tiltSince: nil)
                return
            }
            let since = tiltSince ?? t
            guard t - since >= 0.4 else {
                cal = .lift(start: start, rest: rest, gyro: turned, tiltSince: since)
                return
            }
            switch MountMath.calibrate(level: rest, lifted: gravity, gyro: turned, samples: liftSamples) {
            case let .success(c):
                calibration = c
                filter.reset(pitch: c.pitch)
                previewLaw = ControlLaw(settings: settings)
                steadySinceMs = nil
                endCalibration("Calibrated. Set the front down. The angle should read about 0.")
            case let .failure(e):
                endCalibration(e.message + " Tap Calibrate to try again.")
            }
        }
    }

    private func endCalibration(_ text: String) {
        cal = .inactive
        liftSamples.removeAll()
        calMessage = text
    }

    private var motionFresh: Bool {
        guard motionRunning, let last = lastMotionMs else { return false }
        return nowMs() - last <= ControlLaw.stallMs
    }

    private var motionHz: Double {
        guard motionFresh, let last = sampleTimes.last else { return 0 }
        let recent = sampleTimes.filter { last - $0 <= 1.0 }
        guard let first = recent.first, last > first else { return 0 }
        return Double(recent.count - 1) / (last - first)
    }

    // MARK: - Arming

    private var isCalibrated: Bool {
        guard calibration != nil else { return false }
        if case .inactive = cal { return true }
        return false
    }

    private func blockers() -> [String] {
        let steady = steadySinceMs.map { nowMs() - $0 } ?? 0
        return Arming.blockers(ArmingInputs(signedIn: link.isReady, versionOK: versionOK, calibrated: isCalibrated,
                                            screenAwake: screenAwake, foreground: foreground, motionFresh: motionFresh,
                                            steadyLevelMs: steady, motionHz: motionHz, medianAckMs: link.medianAckMs,
                                            levelWriteOpen: link.levelWriteOpen))
    }

    private func armOnQueue() {
        guard !mode.isActive else { return }
        let missing = blockers()
        guard missing.isEmpty else {
            message = "Not armed. " + missing.joined(separator: " ")
            publish(force: true)
            return
        }
        law = ControlLaw(settings: settings)
        sender = CodeSender()
        session += 1
        failures = 0
        armedAtMs = nowMs()
        message = nil
        mode = .armed
        link.beginWheelie()
        startTimer()
        publish(force: true)
    }

    // MARK: - STOP

    private func stopTapped() {
        guard link.isReady || mode.isActive else {
            message = "Not connected, so STOP cannot be sent. Close the throttle. If the limit had started, +4 may give no throttle power until you reconnect and tap STOP, or turn the bike off and on. If it had not started, +4 is not limited."
            publish(force: true)
            return
        }
        beginStop(nil)
    }

    /// reason is nil when the rider tapped STOP.
    private func beginStop(_ reason: String?) {
        if case .stopping = mode { return }
        mode = .stopping(reason ?? "")
        stopStartMs = nowMs()
        stopWriteMs = -1e12
        stopDelivered = false
        message = stopPrefix + " Sending STOP to the bike..."
        link.beginWheelie()
        startTimer()
        tick()
        publish(force: true)
    }

    private var stopPrefix: String {
        if case let .stopping(reason) = mode, !reason.isEmpty { return "Stopped: \(reason)." }
        return "Stopped."
    }

    private func finishStop(delivered: Bool) {
        if delivered {
            message = stopPrefix + " Close the throttle for a moment. After that +4 is normal, with no limit."
        } else {
            message = stopPrefix + " The bike has not confirmed STOP. Close the throttle. If the limit had started, +4 may give no throttle power until you reconnect and tap STOP, or turn the bike off and on. If it had not started, +4 is not limited."
        }
        mode = .idle
        endLoop()
    }

    private func enterLinkLost(_ reason: String, text: String? = nil) {
        mode = .linkLost(reason)
        message = text ?? "LINK problem: \(reason). The app has stopped sending. Close the throttle. If the limit had started, +4 may give no throttle power until you tap STOP with the bike connected, or turn the bike off and on. If it had not started, +4 is not limited."
        endLoop()
    }

    private func endLoop() {
        link.endWheelie()
        timer?.cancel()
        timer = nil
        previewLaw = ControlLaw(settings: settings)
        publish(force: true)
    }

    // MARK: - Write loop

    private func startTimer() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now() + .milliseconds(10), repeating: .milliseconds(10), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    /// Every 10 ms. The code sender decides when a write is due (at most every 50 ms, never while one is pending).
    private func tick() {
        switch mode {
        case .idle, .linkLost:
            return
        case .stopping:
            stopTick(nowMs())
        case .armed, .faulted:
            armedTick(nowMs())
        }
    }

    private func stopTick(_ t: Double) {
        let elapsed = t - stopStartMs
        if stopDelivered && elapsed >= Self.stopHoldMs {
            finishStop(delivered: true)
            return
        }
        if elapsed >= Self.stopGiveUpMs {
            finishStop(delivered: stopDelivered)
            return
        }
        if !stopDelivered && elapsed >= Self.stopLateMs {
            message = stopPrefix + " The bike has not confirmed STOP yet. Still trying. Close the throttle."
            publish(force: false)
        }
        guard link.isIdle, t - stopWriteMs >= CodeSender.slotMs else { return }
        stopWriteMs = t
        write(code: CodeSender.off, level: 0, at: t) { [weak self] ok in
            guard let self = self, ok, case .stopping = self.mode else { return }
            self.stopDelivered = true
        }
    }

    private func armedTick(_ t: Double) {
        guard link.isReady else {
            enterLinkLost("the bike disconnected")
            return
        }
        if sender.pending {
            if t - sender.last > 250 { enterLinkLost("a write took more than 0.25 s") }
            return
        }
        guard sender.ready(now: t) else { return }
        guard link.isIdle else {
            // Another Bluetooth operation is still open. Do not queue behind it for long.
            if t - max(sender.last, armedAtMs) > 500 { enterLinkLost("the Bluetooth link was busy for 0.5 s") }
            return
        }
        let result = law.step(now: t, lastMotion: lastMotionMs, pitch: filter.pitch, rate: filter.rate, lean: lean)
        if result.stop {
            beginStop(result.reason)
            return
        }
        if law.fault && mode == .armed {
            mode = .faulted(law.faultReason)
            message = "Fault: \(law.faultReason). Close the throttle. The app is asking for zero power. If the limit had started, +4 may give no throttle power. If it had not started, +4 is not limited until the throttle has been closed for a moment. Tap STOP, then calibrate and ARM again."
            publish(force: true)
        }
        guard let code = sender.next(level: result.level, now: t) else { return }
        let mySession = session
        write(code: code, level: sender.level ?? 0, at: t) { [weak self] ok in
            guard let self = self, self.session == mySession else { return }
            if ok {
                self.sender.acknowledged()
                self.failures = 0
            } else {
                self.sender.failed()
                self.failures += 1
                if self.failures >= 3 && self.mode.isArmed { self.enterLinkLost("3 writes were not confirmed") }
            }
        }
        publish(force: false)
    }

    private func write(code: Int, level: Int, at t: Double, done: @escaping (Bool) -> Void) {
        let pitch = filter.pitch, rate = filter.rate
        link.writeWheelie(code: code) { [weak self] ok, ackMs in
            guard let self = self else { return }
            if ok { self.sent += 1 } else { self.failedTotal += 1 }
            self.rows.append(LogRow(ms: t, pitch: pitch, rate: rate, level: level, code: code, ackMs: ackMs, ok: ok))
            if self.rows.count > 40_000 { self.rows.removeFirst(10_000) }
            done(ok)
        }
    }

    // MARK: - Publishing

    private func publish(force: Bool) {
        let t = nowMs()
        if !force && t - lastPublishMs < 1000.0 / 15.0 { return }
        lastPublishMs = t
        var s = WheelieSnapshot()
        s.mode = mode
        s.canStop = link.isReady || mode.isActive
        s.message = message
        s.calibrationStep = calMessage
        s.calibrationDate = calibration?.date
        s.pitch = filter.pitch
        s.rate = filter.rate
        s.lean = lean
        s.level = mode.isArmed ? sender.level : (isCalibrated ? previewLevel : nil)
        s.blockers = mode.isActive ? [] : blockers()
        s.motionHz = motionHz
        s.medianAckMs = link.medianAckMs
        s.sent = sent
        s.failed = failedTotal
        let snapshot = s
        let sink = onSnapshot
        DispatchQueue.main.async { sink?(snapshot) }
    }
}
