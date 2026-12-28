import Foundation
import CoreBluetooth

// CoreBluetooth link to the display: scan, connect, sign in, telemetry, history reads and 00D1 writes.
// Every CoreBluetooth callback and every piece of mutable state here lives on `queue` (one serial queue,
// shared with the wheelie controller). UI-facing events are delivered on the main queue through onEvent.

struct ControlState: Equatable {
    var light: Bool
    var assist: Int
    var mode: Int
}

enum LinkPhase: Equatable {
    case starting, poweredOff, unauthorized, unsupported, idle, scanning, connecting, discovering, signingIn, ready
    case signInRefused
    case failed(String)

    var label: String {
        switch self {
        case .starting: return "Starting Bluetooth"
        case .poweredOff: return "Bluetooth is off or restarting"
        case .unauthorized: return "Bluetooth permission needed"
        case .unsupported: return "Bluetooth LE not available"
        case .idle: return "Not connected"
        case .scanning: return "Searching"
        case .connecting: return "Connecting"
        case .discovering: return "Reading services"
        case .signingIn: return "Signing in"
        case .ready: return "Connected"
        case .signInRefused: return "Sign-in refused (wrong key?)"
        case let .failed(m): return m
        }
    }
    var isReady: Bool { self == .ready }
}

struct DiscoveredDisplay: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var looksLikeDisplay: Bool
    var serial: String?
}

enum LinkEvent {
    case phase(LinkPhase)
    case devices([DiscoveredDisplay])
    case record(TelemetryRecord, raw: [UInt8])
    case control(ControlState)
    case firmwareRevision(String)
    case connectedDevice(id: UUID, name: String)
    case ackStats(medianMs: Double?, lastMs: Double)
    case notice(String?)
    case log(String)
}

struct LinkError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

/// No answer in 3 s. A write may have reached the bike all the same.
struct NoAnswer: Error, CustomStringConvertible {
    let description = "no answer in 3 s"
}

enum WriteEnd { case confirmed, failed, noAnswer }

final class BikeLink: NSObject {
    let queue = DispatchQueue(label: "super73.link", qos: .userInteractive)

    /// Main-queue event sink for the UI model. Set once before start().
    var onEvent: ((LinkEvent) -> Void)?
    /// Link-queue hook for the wheelie controller.
    var onQueueDisconnect: (() -> Void)?

    // State (queue-confined)
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var chars: [String: CBCharacteristic] = [:]
    private var pendingServices = 0
    private var wantConnection = false
    private var rememberedID: UUID?
    private(set) var phase: LinkPhase = .starting
    private var authKey: [UInt8] = BikeProtocol.defaultKey
    private(set) var control = ControlState(light: false, assist: 0, mode: 1)
    private(set) var haveBikeState = false
    /// Telemetry notifications are on, so a level changed on the display is seen at once.
    private var telemetryOn = false
    private var stepper = AssistStepper()
    private var devices: [UUID: DiscoveredDisplay] = [:]
    private var scanStop: DispatchWorkItem?
    private var pollTimer: DispatchSourceTimer?
    private var pollCount = 0
    private var versionKnown = false
    private(set) var firmwareRevision: String?
    private var protocolBlocked = false
    /// True while the wheelie controller owns the control channel (armed or stopping).
    private(set) var wheelieActive = false
    /// Light change waiting for the next wheelie packet.
    private var pendingLight: Bool?
    private var ackSamples: [Double] = []

    // GATT operation queue (one operation in flight at a time)
    private enum OpKind { case read, write, notify }
    private struct Op {
        let kind: OpKind
        let char: CBCharacteristic
        let data: Data?
        let enable: Bool
        let done: (Result<Data?, Error>) -> Void
        /// Only for a write that ended with NoAnswer: called once when its answer comes after all or the connection ends.
        var late: ((Result<Data?, Error>) -> Void)? = nil
        var started: Double = 0
    }
    private var ops: [Op] = []
    private var current: Op?
    private var unanswered = UnansweredWrites<Op>()
    private var opTimeout: DispatchWorkItem?
    private var lastLatched: UInt16?

    private static let restoreID = "super73.central"
    private static let historyDelays: [Double] = [0, 0.010, 0.025, 0.075]

    // MARK: - Public API (any thread)

    func start(rememberedID: UUID?, key: [UInt8]) {
        queue.async {
            self.rememberedID = rememberedID
            self.authKey = key
            self.wantConnection = rememberedID != nil
            if self.central == nil {
                self.central = CBCentralManager(delegate: self, queue: self.queue, options: [
                    CBCentralManagerOptionShowPowerAlertKey: true,
                    CBCentralManagerOptionRestoreIdentifierKey: BikeLink.restoreID,
                ])
            }
        }
    }

    func setKey(_ key: [UInt8]) { queue.async { self.authKey = key } }

    func scan() {
        queue.async {
            guard let c = self.central, c.state == .poweredOn else { return }
            self.devices.removeAll()
            self.emit(.devices([]))
            c.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            if !self.phase.isReady && self.peripheral == nil { self.setPhase(.scanning) }
            self.scanStop?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.stopScanOnQueue() }
            self.scanStop = w
            self.queue.asyncAfter(deadline: .now() + 20, execute: w)
        }
    }

    func stopScan() { queue.async { self.stopScanOnQueue() } }

    func connect(to id: UUID) {
        queue.async {
            self.stopScanOnQueue()
            if let p = self.peripheral, p.identifier != id {
                self.central?.cancelPeripheralConnection(p)
                self.resetSession()   // its answers must not count for the new display
            }
            self.rememberedID = id
            self.wantConnection = true
            self.connectRemembered()
        }
    }

    /// Disconnects and stops auto-reconnect (the remembered device is kept unless forget is true).
    func disconnect(forget: Bool) {
        queue.async {
            self.wantConnection = false
            if forget { self.rememberedID = nil }
            if let p = self.peripheral { self.central?.cancelPeripheralConnection(p) }
            self.peripheral = nil
            self.resetSession()
            self.onQueueDisconnect?()
            self.setPhase(.idle)
        }
    }

    func reconnect() {
        queue.async {
            guard self.rememberedID != nil else { return }
            self.wantConnection = true
            self.connectRemembered()
        }
    }

    /// Lights only: the level and the drive-mode byte are left alone. While the wheelie assist runs, its next
    /// packet carries the change.
    func setLight(_ on: Bool) {
        queue.async {
            if self.wheelieActive { self.pendingLight = on } else { self.writeLight(on) }
        }
    }

    /// One assist level up or down from the level the bike reports. Never more than one level per tap.
    func stepAssist(up: Bool) {
        queue.async {
            guard !self.wheelieActive else { return }
            guard self.isReady, self.haveBikeState, self.telemetryOn else {
                self.emit(.notice("The bike's assist level has not been read yet."))
                return
            }
            switch self.stepper.step(from: self.control.assist, up: up, now: self.now()) {
            case .ignore:
                break
            case let .refuse(why):
                self.emit(.notice(why))
            case let .send(level):
                self.writeLevel(level)
            }
        }
    }

    private static let levelNotConfirmed = "The bike has not confirmed the new assist level."

    private func writeLevel(_ level: Int) {
        writeControl(light: nil, assist: level, mode: nil, done: { [weak self] end, _ in
            switch end {
            case .confirmed: self?.levelWriteOver(true)
            case .failed: self?.levelWriteOver(false)
            case .noAnswer:
                // The write may still reach the bike, and a second one right behind it. So the stepper is not told that
                // this one is over, and it ignores taps until the answer comes or the connection ends.
                self?.emit(.notice(BikeLink.levelNotConfirmed + " The assist buttons stay off until it answers. To get them back sooner, tap Disconnect, then Reconnect."))
            }
        }, late: { [weak self] ok in self?.levelWriteOver(ok) })
    }

    private func levelWriteOver(_ ok: Bool) {
        stepper.finished(now: now())
        emit(.notice(ok ? nil : BikeLink.levelNotConfirmed))
    }

    /// Writes ten history selectors (harmless) to measure write-acknowledge time before arming.
    func measureLink(count: Int = 10) {
        queue.async { self.measureStep(remaining: count) }
    }

    // MARK: - Queue-confined API (wheelie controller)

    var isReady: Bool { phase.isReady && !protocolBlocked }
    var isIdle: Bool { current == nil && ops.isEmpty }
    var medianAckMs: Double? { ackSamples.count >= 5 ? Stats.median(ackSamples) : nil }
    var levelWriteOpen: Bool { stepper.writing }

    /// The only write the wheelie assist makes: a code for the drive-mode byte (0 = off) and any waiting light
    /// change. It takes no level on purpose. Arming, the running assist and STOP never change the assist level.
    func writeWheelie(code: Int, done: @escaping (Bool, Double) -> Void) {
        let light = pendingLight
        pendingLight = nil
        writeControl(light: light, assist: nil, mode: code, done: { [weak self] end, ms in
            let ok = end == .confirmed
            if !ok, let self = self, self.pendingLight == nil { self.pendingLight = light }
            done(ok, ms)
        })
    }

    func beginWheelie() { wheelieActive = true }

    func endWheelie() {
        wheelieActive = false
        if let on = pendingLight {
            pendingLight = nil
            if isReady { writeLight(on) }
        }
    }

    private func writeLight(_ on: Bool) {
        writeControl(light: on, assist: nil, mode: nil, done: { _, _ in })
    }

    /// Writes one 00D1 packet with response; nil fields are left alone. done(end, ackMs) runs once on the queue. After
    /// .noAnswer, late(ok) runs once too: when the answer comes after all (true if the bike took the write), or with
    /// false when the connection ends.
    private func writeControl(light: Bool?, assist: Int?, mode: Int?, done: @escaping (WriteEnd, Double) -> Void,
                              late: ((Bool) -> Void)? = nil) {
        guard isReady, let rx = chars[BikeUUID.rx],
              let packet = try? BikeProtocol.controlPacket(light: light, assist: assist, mode: mode) else {
            done(.failed, 0)
            return
        }
        let t0 = now()
        enqueue(Op(kind: .write, char: rx, data: Data(packet), enable: false, done: { [weak self] result in
            guard let self = self else { return }
            let ms = (self.now() - t0) * 1000
            switch result {
            case .success:
                self.recordAck(ms)
                self.taken(light: light, assist: assist, mode: mode)
                done(.confirmed, ms)
            case let .failure(e):
                self.log("control write not confirmed: \(e)")
                done(e is NoAnswer ? .noAnswer : .failed, ms)
            }
        }, late: { [weak self] result in
            guard let self = self else { return }
            var ok = false
            if case .success = result {
                ok = true
                self.taken(light: light, assist: assist, mode: mode)
            }
            late?(ok)
        }))
    }

    /// The bike has confirmed these fields.
    private func taken(light: Bool?, assist: Int?, mode: Int?) {
        if let v = light { control.light = v }
        if let v = assist {
            control.assist = v
            stepper.note(level: v, now: now())
        }
        if let v = mode { control.mode = v }
        if light != nil || assist != nil { emit(.control(control)) }
    }

    // MARK: - Internals

    private func emit(_ e: LinkEvent) {
        let sink = onEvent
        DispatchQueue.main.async { sink?(e) }
    }

    private func log(_ m: String) { emit(.log(m)) }

    private func setPhase(_ p: LinkPhase) {
        guard p != phase else { return }
        phase = p
        emit(.phase(p))
    }

    private func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func recordAck(_ ms: Double) {
        ackSamples.append(ms)
        if ackSamples.count > 40 { ackSamples.removeFirst(ackSamples.count - 40) }
        emit(.ackStats(medianMs: medianAckMs, lastMs: ms))
    }

    private func stopScanOnQueue() {
        scanStop?.cancel()
        scanStop = nil
        if central?.isScanning == true { central?.stopScan() }
        if phase == .scanning { setPhase(.idle) }
    }

    private func connectRemembered() {
        guard let c = central, c.state == .poweredOn, let id = rememberedID else { return }
        if let p = peripheral, p.identifier == id {
            if p.state == .connected {
                if !phase.isReady { discover(p) }
                return
            }
            c.connect(p, options: nil)
            setPhase(.connecting)
            return
        }
        guard let p = c.retrievePeripherals(withIdentifiers: [id]).first else {
            setPhase(.failed("Display not found. Search again."))
            return
        }
        peripheral = p
        p.delegate = self
        c.connect(p, options: nil)  // a pending connect never times out: auto-reconnect when in range
        setPhase(.connecting)
    }

    private func discover(_ p: CBPeripheral) {
        chars.removeAll()
        setPhase(.discovering)
        p.discoverServices([CBUUID(string: BikeUUID.appService), CBUUID(string: BikeUUID.authService),
                            CBUUID(string: BikeUUID.deviceInfoService)])
    }

    private func resetSession() {
        let pending = (current.map { [$0] } ?? []) + ops
        current = nil
        ops.removeAll()
        opTimeout?.cancel()
        opTimeout = nil
        chars.removeAll()   // first, so a failure handler cannot queue a new operation
        for op in pending { op.done(.failure(LinkError("disconnected"))) }
        for op in unanswered.end() { op.late?(.failure(LinkError("disconnected"))) }
        pollTimer?.cancel()
        pollTimer = nil
        lastLatched = nil
        haveBikeState = false
        telemetryOn = false
        pendingLight = nil
        ackSamples.removeAll()
        protocolBlocked = false
        versionKnown = false
    }

    // MARK: GATT queue

    private func enqueue(_ op: Op) {
        ops.append(op)
        pump()
    }

    private func pump() {
        guard current == nil, !ops.isEmpty else { return }
        guard let p = peripheral, p.state == .connected else {
            let pending = ops
            ops.removeAll()
            for op in pending { op.done(.failure(LinkError("not connected"))) }
            return
        }
        var op = ops.removeFirst()
        op.started = now()
        current = op
        switch op.kind {
        case .read: p.readValue(for: op.char)
        case .write: p.writeValue(op.data ?? Data(), for: op.char, type: .withResponse)
        case .notify: p.setNotifyValue(op.enable, for: op.char)
        }
        let w = DispatchWorkItem { [weak self] in self?.noAnswer() }
        opTimeout = w
        queue.asyncAfter(deadline: .now() + 3, execute: w)
    }

    /// 3 s are over: go on with the next operation. The answer to a write can still come, so the write is kept.
    private func noAnswer() {
        guard let op = current else { return }
        current = nil
        opTimeout = nil
        if op.kind == .write { unanswered.add(op, to: op.char.uuid.uuidString) }
        op.done(.failure(NoAnswer()))
        pump()
    }

    private func finish(_ kind: OpKind, _ char: CBCharacteristic, _ result: Result<Data?, Error>) {
        guard let op = current, op.kind == kind, op.char.uuid == char.uuid else { return }
        current = nil
        opTimeout?.cancel()
        opTimeout = nil
        op.done(result)
        pump()
    }

    private func read(_ uuid: String, _ done: @escaping (Result<Data?, Error>) -> Void) {
        guard let c = chars[uuid] else { done(.failure(LinkError("missing \(uuid)"))); return }
        enqueue(Op(kind: .read, char: c, data: nil, enable: false, done: done))
    }

    private func write(_ uuid: String, _ bytes: [UInt8], _ done: @escaping (Result<Data?, Error>) -> Void) {
        guard let c = chars[uuid] else { done(.failure(LinkError("missing \(uuid)"))); return }
        enqueue(Op(kind: .write, char: c, data: Data(bytes), enable: false, done: done))
    }

    // MARK: Session

    private func startSession() {
        if chars[BikeUUID.firmwareRevision] != nil {
            read(BikeUUID.firmwareRevision) { [weak self] r in
                guard let self = self else { return }
                if case let .success(d) = r, let d = d {
                    let rev = String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
                    self.firmwareRevision = rev
                    self.emit(.firmwareRevision(rev))
                    if rev != "221122" {
                        // ble_protocol.md: select v1 only for 221122; 250426 is v2 (00C1), others unknown.
                        self.protocolBlocked = true
                        self.log("display build \(rev) is not protocol v1 (221122): control writes are disabled")
                    }
                }
                self.authenticate()
            }
        } else {
            authenticate()
        }
    }

    private func authenticate() {
        guard chars[BikeUUID.authChallenge] != nil, chars[BikeUUID.authResponse] != nil,
              chars[BikeUUID.authState] != nil, chars[BikeUUID.rx] != nil,
              chars[BikeUUID.historySelector] != nil, chars[BikeUUID.telemetry] != nil else {
            setPhase(.failed("This device is not a supported display"))
            return
        }
        setPhase(.signingIn)
        read(BikeUUID.authChallenge) { [weak self] r in
            guard let self = self else { return }
            guard case let .success(d) = r, let challenge = d.map({ [UInt8]($0) }), challenge.count == 20,
                  let response = try? BikeProtocol.authResponse(challenge: challenge, key: self.authKey) else {
                self.setPhase(.failed("Could not read the sign-in challenge"))
                return
            }
            self.write(BikeUUID.authResponse, response) { r2 in
                if case let .failure(e) = r2 {
                    self.setPhase(.failed("Sign-in not confirmed: \(e)"))
                    return
                }
                self.read(BikeUUID.authState) { r3 in
                    guard case let .success(d3) = r3, let state = d3?.first else {
                        self.setPhase(.signInRefused)
                        self.wantConnection = false
                        return
                    }
                    if state == 0 {
                        self.setPhase(.signInRefused)
                        self.wantConnection = false  // the display drops the link on a wrong key; do not loop
                        return
                    }
                    self.signedIn()
                }
            }
        }
    }

    private func signedIn() {
        if let tx = chars[BikeUUID.telemetry] {
            enqueue(Op(kind: .notify, char: tx, data: nil, enable: true, done: { [weak self] r in
                switch r {
                case .success:
                    self?.telemetryOn = true
                case let .failure(e):
                    self?.log("telemetry notifications failed: \(e)")
                }
            }))
        }
        setPhase(.ready)
        if let p = peripheral { emit(.connectedDevice(id: p.identifier, name: p.name ?? "Display")) }
        for id in [RecordID.state, RecordID.battery, RecordID.speed, RecordID.odometer, RecordID.range, RecordID.versions] {
            readHistory(id) { _ in }
        }
        measureStep(remaining: 10)
        startPolling()
    }

    private func startPolling() {
        pollTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.poll() }
        pollTimer = t
        t.resume()
    }

    private func poll() {
        guard phase.isReady, !wheelieActive, isIdle else { return }
        pollCount += 1
        if pollCount % 5 == 0 { readHistory(RecordID.state) { _ in } }
        if pollCount % 15 == 0 { readHistory(RecordID.battery) { _ in } }
        if !versionKnown && pollCount % 5 == 2 { readHistory(RecordID.versions) { _ in } }
        // Arming needs a median write time under 80 ms. Measure again while it is missing or too slow.
        if pollCount % 5 == 3 && (medianAckMs ?? Double.infinity) >= Arming.maxMedianAckMs { measureStep(remaining: 10) }
    }

    private func measureStep(remaining: Int) {
        guard remaining > 0, phase.isReady, !wheelieActive else { return }
        guard isIdle else {   // time a write on its own, not the wait behind other operations
            queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.measureStep(remaining: remaining) }
            return
        }
        let t0 = now()
        write(BikeUUID.historySelector, BikeProtocol.selector(RecordID.display)) { [weak self] r in
            guard let self = self else { return }
            if case .success = r {
                self.recordAck((self.now() - t0) * 1000)
                self.lastLatched = nil  // selector moved; the next history read needs its barrier check again
            }
            self.queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.measureStep(remaining: remaining - 1) }
        }
    }

    // MARK: History reads (selector 0x1564, validated result from 0x155F)

    func readHistory(_ id: UInt16, done: @escaping ([UInt8]?) -> Void) {
        guard phase.isReady else { done(nil); return }
        if (lastLatched == nil || lastLatched == id) && id != RecordID.display {
            // Cache barrier: select a different known record first so a stale copy of the target is not accepted.
            historyRaw(RecordID.display) { [weak self] _ in self?.historyRaw(id, done) }
        } else {
            historyRaw(id, done)
        }
    }

    private func historyRaw(_ id: UInt16, _ done: @escaping ([UInt8]?) -> Void) {
        write(BikeUUID.historySelector, BikeProtocol.selector(id)) { [weak self] r in
            guard let self = self else { return }
            if case .failure = r { done(nil); return }
            self.historyAttempt(id, 0, done)
        }
    }

    private func historyAttempt(_ id: UInt16, _ i: Int, _ done: @escaping ([UInt8]?) -> Void) {
        let go: () -> Void = { [weak self] in
            guard let self = self else { return }
            self.read(BikeUUID.rx) { r in
                if case let .success(d) = r, let d = d {
                    let bytes = [UInt8](d)
                    if bytes.count == 10, BikeProtocol.packetID(bytes) == id {
                        self.lastLatched = id
                        self.handleRecord(bytes)
                        done(bytes)
                        return
                    }
                }
                if i + 1 < BikeLink.historyDelays.count {
                    self.historyAttempt(id, i + 1, done)
                } else {
                    done(nil)
                }
            }
        }
        let delay = BikeLink.historyDelays[i]
        if delay > 0 { queue.asyncAfter(deadline: .now() + delay, execute: go) } else { go() }
    }

    private func handleRecord(_ bytes: [UInt8]) {
        let rec = BikeProtocol.decode(bytes)
        switch rec {
        case let .state(assist, light, mode):
            control = ControlState(light: light, assist: assist, mode: mode)
            stepper.note(level: assist, now: now())
            haveBikeState = true
            emit(.control(control))
        case let .versions(controller, _):
            if controller != 0 { versionKnown = true }
        default:
            break
        }
        emit(.record(rec, raw: bytes))
    }
}

// MARK: - CBCentralManagerDelegate

extension BikeLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if phase == .starting || phase == .poweredOff || phase == .unauthorized { setPhase(.idle) }
            if let p = peripheral, p.state == .connected {
                discover(p)
            } else if wantConnection {
                connectRemembered()
            }
        case .poweredOff, .resetting:
            resetSession()
            // A reset makes the peripheral object invalid. Without one, connectRemembered looks the display up again.
            if central.state == .resetting { peripheral = nil }
            setPhase(.poweredOff)
            onQueueDisconnect?()
        case .unauthorized:
            setPhase(.unauthorized)
        case .unsupported:
            setPhase(.unsupported)
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let ps = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral], let p = ps.first {
            peripheral = p
            p.delegate = self
            rememberedID = p.identifier
            wantConnection = true
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        var looks = false
        var serial: String? = nil
        if let m = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            let b = [UInt8](m)
            if b.count >= 2 && b[0] == 0x0F && b[1] == 0x02 {
                looks = true
                if b.count >= 10 { serial = BikeProtocol.hex(Array(b[2..<10]), separator: "") }
            }
        }
        if name == nil && !looks { return }
        let rssi = RSSI.intValue == 127 ? -100 : RSSI.intValue
        devices[peripheral.identifier] = DiscoveredDisplay(id: peripheral.identifier, name: name ?? "Unnamed",
                                                           rssi: rssi, looksLikeDisplay: looks, serial: serial)
        let list = devices.values.sorted {
            if $0.looksLikeDisplay != $1.looksLikeDisplay { return $0.looksLikeDisplay }
            return $0.rssi > $1.rssi
        }
        emit(.devices(list))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        log("connected to \(peripheral.name ?? "display")")
        discover(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        log("connect failed: \(error?.localizedDescription ?? "unknown")")
        if wantConnection, peripheral.identifier == rememberedID {
            setPhase(.connecting)
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.connectRemembered() }
        } else {
            setPhase(.failed("Could not connect"))
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        resetSession()
        onQueueDisconnect?()
        let reason = error?.localizedDescription ?? "no error"
        log("disconnected (\(reason))")
        if wantConnection {
            setPhase(.connecting)
            central.connect(peripheral, options: nil)
        } else if phase != .signInRefused {
            setPhase(.idle)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BikeLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        let services = peripheral.services ?? []
        if let error = error {
            setPhase(.failed("Service discovery failed: \(error.localizedDescription)"))
            return
        }
        pendingServices = services.count
        if services.isEmpty {
            setPhase(.failed("No bike services found"))
            return
        }
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        for c in service.characteristics ?? [] { chars[c.uuid.uuidString.uppercased()] = c }
        pendingServices -= 1
        if pendingServices == 0 { startSession() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        if let op = current, op.kind == .read, op.char.uuid == characteristic.uuid {
            if let e = error { finish(.read, characteristic, .failure(e)) } else { finish(.read, characteristic, .success(characteristic.value)) }
            return
        }
        if characteristic.uuid.uuidString.uppercased() == BikeUUID.telemetry, error == nil, let v = characteristic.value {
            handleRecord([UInt8](v))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        let result: Result<Data?, Error>
        if let e = error { result = .failure(e) } else { result = .success(nil) }
        if let op = unanswered.answered(on: characteristic.uuid.uuidString) {
            op.late?(result)
        } else {
            finish(.write, characteristic, result)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        if let e = error { finish(.notify, characteristic, .failure(e)) } else { finish(.notify, characteristic, .success(nil)) }
    }
}

// MARK: - Added after build 8: one level of a lock or cap code

extension BikeLink {
    /// Writes one level, exactly one step from the one the bike reports. LockCode decides which and when; this only does
    /// what stepAssist does, without its 5 s before +4. Everything build 8 asks of a level step is asked here too, and the
    /// stepper hears of it, so the level control's own rules are true during the write and after it.
    ///
    /// It waits until nothing else is under way, for 0.4 s at most, as measureStep does. In the middle of a history read the
    /// level would be written between the choice of the record and its answer, and the answer would be the old level.
    ///
    /// Both answers come on the main queue, after the level itself was reported there. `done` comes once, with the seconds
    /// that the write took by itself, without the waiting. After .noAnswer, `late` comes once as well: true if the bike took
    /// the level after all, false when the connection ended without a word.
    func writeCodeLevel(_ level: Int, done: @escaping (LockCode.Answer, Double) -> Void, late: @escaping (Bool) -> Void) {
        func tell(_ answer: LockCode.Answer, _ ms: Double = 0) { DispatchQueue.main.async { done(answer, ms / 1000) } }
        func attempt(_ turns: Int) {
            // Asked again after each wait: the wheelie assist, the link or the level can have changed.
            guard isReady, haveBikeState, telemetryOn, !wheelieActive else { return tell(.notSent) }
            guard isIdle else {
                guard turns > 0 else { return tell(.notSent) }
                queue.asyncAfter(deadline: .now() + 0.02) { attempt(turns - 1) }
                return
            }
            guard stepper.open(level: level, from: control.assist, now: now()) else { return tell(.notSent) }
            writeControl(light: nil, assist: level, mode: nil, done: { [weak self] end, ms in
                switch end {
                case .confirmed:
                    self?.levelWriteOver(true)
                    tell(.confirmed, ms)
                case .failed:
                    self?.levelWriteOver(false)
                    tell(.failed, ms)
                case .noAnswer:
                    // As in writeLevel: it can still arrive, so the stepper is not told that it is over.
                    self?.emit(.notice(BikeLink.levelNotConfirmed + " The assist buttons stay off until it answers. To get them back sooner, tap Disconnect, then Reconnect."))
                    tell(.noAnswer, ms)
                }
            }, late: { [weak self] ok in
                self?.levelWriteOver(ok)
                DispatchQueue.main.async { late(ok) }
            })
        }
        queue.async { attempt(20) }
    }

    /// Writes one code of the amp limit's knock to the drive-mode byte, and leaves the level and the lights alone. LimitKnock decides
    /// which and when. 0 is the assist's word for off, which clears a knock that was cut off. 2 could arm it, so it cannot leave from
    /// here. Nothing is written while the assist has the byte, while a level of a lock code is open, or while anything else is under
    /// way: then the answer is .notSent, and LimitKnock asks again a moment later. So no code ever waits in the line, where ARM or
    /// STOP would have to wait behind it.
    /// `done` comes once, on the main queue.
    func writeLimitCode(_ code: Int, done: @escaping (LimitKnock.Answer) -> Void) {
        queue.async {
            guard code == 0 || code == 1 || (3...11).contains(code), self.isReady, !self.wheelieActive, !self.levelWriteOpen, self.isIdle else {
                DispatchQueue.main.async { done(.notSent) }
                return
            }
            self.writeControl(light: nil, assist: nil, mode: code, done: { end, _ in
                DispatchQueue.main.async { done(end == .confirmed ? .confirmed : end == .failed ? .failed : .noAnswer) }
            })
        }
    }
}
