import Foundation

// Stand-ins for ci/limit_link.sh: as much of CoreBluetooth and CoreMotion as BikeLink.swift and WheelieController.swift use, and a
// made-up display that takes one operation at a time.

enum RideClock { static var now: Double { ProcessInfo.processInfo.systemUptime } }

// MARK: CoreBluetooth

struct CBUUID: Equatable {
    let uuidString: String
    init(string: String) { uuidString = string }
}
enum CBManagerState { case unknown, resetting, unsupported, unauthorized, poweredOff, poweredOn }
enum CBPeripheralState { case disconnected, connecting, connected }
enum CBCharacteristicWriteType { case withResponse }
let CBCentralManagerOptionShowPowerAlertKey = "a", CBCentralManagerOptionRestoreIdentifierKey = "b", CBCentralManagerScanOptionAllowDuplicatesKey = "c"
let CBCentralManagerRestoredStatePeripheralsKey = "d", CBAdvertisementDataLocalNameKey = "e", CBAdvertisementDataManufacturerDataKey = "f"

final class CBCharacteristic {
    let uuid: CBUUID
    var value: Data?
    init(_ id: String) { uuid = CBUUID(string: id) }
}
final class CBService {
    var characteristics: [CBCharacteristic]?
    init(_ all: [CBCharacteristic]) { characteristics = all }
}
protocol CBCentralManagerDelegate: AnyObject {
    func centralManagerDidUpdateState(_ central: CBCentralManager)
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral)
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?)
}
protocol CBPeripheralDelegate: AnyObject {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?)
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?)
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?)
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?)
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?)
}
final class CBCentralManager {
    static var last: CBCentralManager!
    weak var delegate: CBCentralManagerDelegate?
    let queue: DispatchQueue, state = CBManagerState.poweredOn, isScanning = false
    init(delegate: CBCentralManagerDelegate, queue: DispatchQueue, options: [String: Any]) {
        (self.delegate, self.queue) = (delegate, queue)
        Self.last = self
        queue.async { delegate.centralManagerDidUpdateState(self) }
    }
    func scanForPeripherals(withServices: [CBUUID]?, options: [String: Any]?) {}
    func stopScan() {}
    func retrievePeripherals(withIdentifiers: [UUID]) -> [CBPeripheral] { [CBPeripheral.bike] }
    func connect(_ p: CBPeripheral, options: [String: Any]?) {
        queue.asyncAfter(deadline: .now() + 0.1) {
            p.state = .connected
            self.delegate?.centralManager(self, didConnect: p)
        }
    }
    func cancelPeripheralConnection(_ p: CBPeripheral) { p.state = .disconnected }
    /// The bike is out of reach, and comes back when the app connects again.
    func drop() {
        queue.async {
            let p = CBPeripheral.bike
            p.state = .disconnected
            p.connection += 1
            self.delegate?.centralManager(self, didDisconnectPeripheral: p, error: nil)
        }
    }
}

/// The display. Everything here is on the link's queue.
final class CBPeripheral {
    static let bike = CBPeripheral()
    let identifier = UUID(), name: String? = "made up"
    var state = CBPeripheralState.disconnected
    weak var delegate: CBPeripheralDelegate?
    var services: [CBService]?
    var connection = 0
    private var queue: DispatchQueue { CBCentralManager.last.queue }

    /// How long an answer to a write takes, and whether the next writes to the drive-mode byte are refused.
    var ack = 0.04, refuse = 0
    /// The next 1 is confirmed and not taken.
    var losesOne = false
    /// The drive-mode byte, every value that was written to it, and when.
    private(set) var byte = 1
    var written: [(code: Int, t: Double)] = []
    var busy = 0
    /// Every operation: whether it was a write to the drive-mode byte, when it began, and when it was over.
    private(set) var ops: [(isByte: Bool, from: Double, to: Double)] = []
    private var controller = LimitController(), frame = 1, ticks = 0, said = 350, selected: UInt16 = 0
    var isThrottleOpen = false
    var inForce: Int { controller.inForce }
    var assist: LimitController.Assist { controller.assist }
    var knocks: [Int] { controller.knocks }
    var version = { (n: Int) in n }   // another firmware says its own
    private var timer: DispatchSourceTimer?

    private let all: [String: CBCharacteristic] = Dictionary(uniqueKeysWithValues: [
        BikeUUID.telemetry, BikeUUID.rx, BikeUUID.historySelector, BikeUUID.authChallenge, BikeUUID.authResponse, BikeUUID.authState,
        BikeUUID.firmwareRevision].map { ($0, CBCharacteristic($0)) })

    func switchOn() {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.pass() }
        timer = t
        t.resume()
    }

    private func pass() {
        ticks += 1
        if ticks % 10 == 0 { frame = byte }
        controller.pass(byte: frame, isThrottleOpen: isThrottleOpen)
        if ticks % 300 == 0 && controller.version != said {
            said = controller.version
            // The display passes on what is new.
            queue.asyncAfter(deadline: .now() + 0.5) { [self] in
                guard state == .connected else { return }
                all[BikeUUID.telemetry]!.value = Data(record(RecordID.versions))
                delegate?.peripheral(self, didUpdateValueFor: all[BikeUUID.telemetry]!, error: nil)
            }
        }
    }

    private func record(_ id: UInt16) -> [UInt8] {
        let head = [UInt8(id >> 8), UInt8(id & 255)], n = version(said)
        switch id {
        case RecordID.versions: return head + [0, 0, UInt8(n >> 8), UInt8(n & 255), 0, 0, 0, 0]
        case RecordID.state: return head + [2, 0, 0, UInt8(byte), 0, 0, 0, 0]
        default: return head + [UInt8](repeating: 0, count: 8)
        }
    }

    private func later(_ seconds: Double, isByte: Bool = false, _ what: @escaping () -> Void) {
        let mine = connection, i = ops.count
        ops.append((isByte, RideClock.now, .infinity))
        busy += 1
        precondition(busy == 1, "one operation at a time")
        queue.asyncAfter(deadline: .now() + seconds) { [self] in
            busy -= 1
            ops[i].to = RideClock.now
            if mine == connection && state == .connected { what() }
        }
    }

    func discoverServices(_ ids: [CBUUID]) {
        services = [CBService(Array(all.values))]
        queue.async { self.delegate?.peripheral(self, didDiscoverServices: nil) }
    }
    func discoverCharacteristics(_: [CBUUID]?, for service: CBService) {
        queue.async { self.delegate?.peripheral(self, didDiscoverCharacteristicsFor: service, error: nil) }
    }
    func setNotifyValue(_ on: Bool, for c: CBCharacteristic) {
        later(0.02) { self.delegate?.peripheral(self, didUpdateNotificationStateFor: c, error: nil) }
    }
    func readValue(for c: CBCharacteristic) {
        later(0.03) { [self] in
            switch c.uuid.uuidString {
            case BikeUUID.firmwareRevision: c.value = Data("221122".utf8)
            case BikeUUID.authChallenge: c.value = Data(count: 20)
            case BikeUUID.authState: c.value = Data([1])
            default: c.value = Data(record(selected))
            }
            delegate?.peripheral(self, didUpdateValueFor: c, error: nil)
        }
    }
    func writeValue(_ data: Data, for c: CBCharacteristic, type: CBCharacteristicWriteType) {
        let bytes = [UInt8](data)
        if c.uuid.uuidString == BikeUUID.historySelector { selected = UInt16(bytes[0]) << 8 | UInt16(bytes[1]) }
        guard c.uuid.uuidString == BikeUUID.rx else { return later(ack) { self.delegate?.peripheral(self, didWriteValueFor: c, error: nil) } }
        precondition(bytes[0] == 0 && bytes[1] == 0xD1 && bytes[2] == 0xFF && bytes[3] == 0xFF, "only the drive-mode byte")
        written.append((Int(bytes[4]), RideClock.now))
        let isRefused = refuse > 0
        if isRefused { refuse -= 1 }
        later(ack, isByte: true) { [self] in
            if losesOne && bytes[4] == 1 { losesOne = false } else if !isRefused { byte = Int(bytes[4]) }
            delegate?.peripheral(self, didWriteValueFor: c, error: isRefused ? LinkError("refused") : nil)
        }
    }
}

// MARK: CoreMotion

struct CMAcceleration { var x = 0.0, y = 0.0, z = 0.0 }
struct CMDeviceMotion { var timestamp = 0.0, rotationRate = CMAcceleration(), gravity = CMAcceleration(), userAcceleration = CMAcceleration() }

/// The phone in its mount. `turn` is how fast the front goes up, in degrees per second.
final class CMMotionManager {
    static var turn = 0.0
    let isDeviceMotionAvailable = true
    var deviceMotionUpdateInterval = 0.01
    private var timer: DispatchSourceTimer?
    private var gravity = CMAcceleration(x: 0, y: 0, z: -1)

    func startDeviceMotionUpdates(to queue: OperationQueue, withHandler tell: @escaping (CMDeviceMotion?, Error?) -> Void) {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue.underlyingQueue)
        t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
        var last = RideClock.now
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let now = RideClock.now, w = Self.turn * .pi / 180, a = w * (now - last)
            last = now
            // Turning about x turns gravity the other way.
            let (y, z) = (self.gravity.y, self.gravity.z)
            self.gravity.y = y * cos(a) + z * sin(a)
            self.gravity.z = z * cos(a) - y * sin(a)
            tell(CMDeviceMotion(timestamp: now, rotationRate: CMAcceleration(x: w), gravity: self.gravity), nil)
        }
        timer = t
        t.resume()
    }
    func stopDeviceMotionUpdates() {
        timer?.cancel()
        timer = nil
    }
}
