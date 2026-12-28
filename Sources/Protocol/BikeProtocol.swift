import Foundation
import CryptoKit

// Protocol v1 of the COMODULE display (build 221122) on the SUPER73 RX.
// Pure logic: no UIKit, SwiftUI or CoreBluetooth here, so the unit tests can run it directly.
// Python twin: reference/protocol_ref.py

enum BikeUUID {
    static let base = "-1212-EFDE-1523-785FEABCD123"
    static func full(_ short: String) -> String { "0000" + short.uppercased() + base }

    static let appService = full("1554")
    static let telemetry = full("155E")        // notify: 10-byte records
    static let rx = full("155F")               // write 00D1; read history results
    static let historySelector = full("1564")  // write a 2-byte record ID

    static let authService = full("2554")
    static let authKeyUpdate = full("2555")
    static let authChallenge = full("2556")
    static let authResponse = full("2557")
    static let authState = full("2558")

    static let deviceInfoService = "180A"
    static let firmwareRevision = "2A26"

    /// Manufacturer data company ID in the display's advertising (little-endian on air).
    static let companyId: UInt16 = 0x020F
}

enum RecordID {
    static let state: UInt16 = 0x0300      // assist, light, drive-mode byte (confirmed)
    static let battery: UInt16 = 0x0200    // charge % (inferred from controller CAN 0x200)
    static let speed: UInt16 = 0x0201      // speed 0.01 km/h (inferred from controller CAN 0x201)
    static let odometer: UInt16 = 0x0202   // total distance, 100 m units (confirmed)
    static let range: UInt16 = 0x0203      // display's range estimate, km (confirmed by one sample)
    static let versions: UInt16 = 0xFAFA   // motor-controller and BMS versions
    static let display: UInt16 = 0xFCFC    // display/STM version state
}

enum ProtocolError: Error, Equatable {
    case outOfRange(String)
    case badLength(Int)
}

/// One decoded 10-byte record.
enum TelemetryRecord: Equatable {
    case state(assist: Int, light: Bool, mode: Int)
    case battery(percent: Int)
    case speed(kmh: Double)
    case odometer(meters: Int)
    case range(km: Int)
    case versions(controller: UInt32, bms: UInt32)
    case display(stm: Int, variant: Int)
    case unknown(id: UInt16)
    case invalid

    /// Name used in vectors.json ("kind").
    var kind: String {
        switch self {
        case .state: return "state"
        case .battery: return "battery"
        case .speed: return "speed"
        case .odometer: return "odometer"
        case .range: return "range"
        case .versions: return "versions"
        case .display: return "display"
        case .unknown: return "unknown"
        case .invalid: return "invalid"
        }
    }
}

enum ControllerVersionStatus: Equatable {
    /// A build whose wheelie codes this app speaks: 341, 345 or 346.
    case accepted(Int)
    case other(Int)
    case unknown(UInt32)
}

enum BikeProtocol {
    static let marker: UInt8 = 1
    static let defaultKey = [UInt8](repeating: 0xFF, count: 20)

    /// A field set to this value is left as it is by the display.
    static let leaveAlone: UInt8 = 0xFF

    /// 00D1 control command, always 10 bytes, written with response. nil leaves that field alone (0xFF): the
    /// display checks each field on its own and skips one that is out of range (read from the display's code,
    /// not yet tried on the bike).
    static func controlPacket(light: Bool?, assist: Int?, mode: Int?) throws -> [UInt8] {
        var lightByte = leaveAlone
        var assistByte = leaveAlone
        var modeByte = leaveAlone
        if let on = light { lightByte = on ? 1 : 0 }
        if let level = assist {
            guard (0...4).contains(level) else { throw ProtocolError.outOfRange("assist") }
            assistByte = UInt8(level)
        }
        if let code = mode {
            guard (0...11).contains(code) else { throw ProtocolError.outOfRange("mode") }
            modeByte = UInt8(code)
        }
        return [0x00, 0xD1, lightByte, assistByte, modeByte, marker, 0, 0, 0, 0]
    }

    /// SHA-1(challenge || key), written to 0x2557.
    static func authResponse(challenge: [UInt8], key: [UInt8]) throws -> [UInt8] {
        guard challenge.count == 20 else { throw ProtocolError.badLength(challenge.count) }
        guard key.count == 20 else { throw ProtocolError.badLength(key.count) }
        let digest = Insecure.SHA1.hash(data: Data(challenge + key))
        return Array(digest)
    }

    /// 40 hex digits. Spaces, colons, dashes and a leading 0x are ignored. Empty text means the default key.
    static func parseHexKey(_ text: String) -> [UInt8]? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("0x") { s = String(s.dropFirst(2)) }
        s = String(s.filter { !" :-\t\n".contains($0) })
        if s.isEmpty { return defaultKey }
        guard s.count == 40, s.allSatisfy({ $0.isHexDigit }) else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(20)
        var index = s.startIndex
        while index < s.endIndex {
            let next = s.index(index, offsetBy: 2)
            guard let byte = UInt8(s[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }

    static func selector(_ id: UInt16) -> [UInt8] { [UInt8(id >> 8), UInt8(id & 0xFF)] }

    static func packetID(_ p: [UInt8]) -> UInt16? {
        guard p.count >= 2 else { return nil }
        return UInt16(p[0]) << 8 | UInt16(p[1])
    }

    static func littleEndian(_ p: [UInt8], _ offset: Int, _ count: Int) -> UInt32 {
        var v: UInt32 = 0
        var i = offset + count - 1
        while i >= offset {
            v = (v << 8) | UInt32(p[i])
            i -= 1
        }
        return v
    }

    static func bigEndian(_ p: [UInt8], _ offset: Int, _ count: Int) -> UInt32 {
        var v: UInt32 = 0
        for i in offset..<(offset + count) { v = (v << 8) | UInt32(p[i]) }
        return v
    }

    /// Decodes one v1 record (a 155E notification or a validated history read from 155F).
    static func decode(_ p: [UInt8]) -> TelemetryRecord {
        guard p.count == 10, let id = packetID(p) else { return .invalid }
        switch id {
        case RecordID.state:
            let assist = Int(p[2]), light = Int(p[4]), mode = Int(p[5])
            guard assist <= 4, light <= 1 else { return .invalid }
            return .state(assist: assist, light: light == 1, mode: mode)
        case RecordID.odometer:
            return .odometer(meters: Int(littleEndian(p, 6, 4)) * 100)
        case RecordID.range:
            return .range(km: Int(p[8]) | (Int(p[9] & 0x0F) << 8))
        case RecordID.speed:
            let raw = littleEndian(p, 2, 2)
            let kmh = Double(raw) / 100.0
            guard kmh <= 99.0 else { return .invalid }
            return .speed(kmh: kmh)
        case RecordID.battery:
            let pct = Int(p[2])
            guard pct <= 100 else { return .invalid }
            return .battery(percent: pct)
        case RecordID.versions:
            return .versions(controller: bigEndian(p, 2, 4), bms: bigEndian(p, 6, 4))
        case RecordID.display:
            return .display(stm: Int(bigEndian(p, 2, 3)), variant: Int(p[5]) | (Int(p[6]) << 8))
        default:
            return .unknown(id: id)
        }
    }

    /// Controller builds whose wheelie codes this app speaks. Anything else is refused.
    static let acceptedVersions: Set<Int> = [341, 345, 346, 350, 351, 352, 353, 354]
    static let acceptedNames = "r341, r345, r346 or r350"

    /// FAFA bytes 2...5, big-endian, read the same way as the reference page: 341, 345 and 346 are accepted; another
    /// value in 300...399 is another build; anything else counts as not readable.
    static func controllerVersionStatus(_ v: UInt32) -> ControllerVersionStatus {
        if v <= 399, acceptedVersions.contains(Int(v)) { return .accepted(Int(v)) }
        if (300...399).contains(v) { return .other(Int(v)) }
        return .unknown(v)
    }

    static func hex(_ bytes: [UInt8], separator: String = " ") -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: separator)
    }

    static func bytes(fromHex s: String) -> [UInt8]? {
        let clean = s.filter { !$0.isWhitespace }
        guard clean.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let b = UInt8(clean[index..<next], radix: 16) else { return nil }
            out.append(b)
            index = next
        }
        return out
    }
}

// MARK: - Assist buttons

enum AssistStep: Equatable {
    case send(Int)
    case ignore
    case refuse(String)
}

/// Rules for the assist buttons on the ride screen: one level per tap, no write within 200 ms after the last one
/// was over, and no step to +4 within 5 s after the bike left level 0. From level 0 or +1 straight to +4 with the
/// throttle open gives full power at once, and at a standstill 0 to +4 within 4 s locks the bike, so the app does neither.
/// Why 200 ms: on r341 and r340, levels that reach the controller faster than about one per 50 ms right after the
/// throttle is closed can make the motor push harder for about 0.1 s. Nobody has measured how fast the display
/// passes its level on, so the app leaves more room. The gap counts from the end of a write, not from its start, so that
/// it also holds at the display when a write is slow. A tap that comes too early is ignored, not kept for later.
struct AssistStepper {
    static let minGap = 0.2
    static let lockGuard = 5.0
    /// The last level write is not over. This includes one that has had no answer in time.
    private(set) var writing = false
    /// The open write started at level 0.
    private var fromZero = false
    private var lastEnd: Double? = nil
    private var lastLevel: Int? = nil
    private var lastAtZero: Double? = nil

    /// Call for every level the bike reports.
    mutating func note(level: Int, now: Double) {
        if level == 0 || lastLevel == 0 { lastAtZero = now }   // at 0, or left it at some time since the last report
        lastLevel = level
    }

    /// Call when the write of the level that step gave is over: acknowledged, failed, or the connection has ended.
    /// Not when an answer is only late: the write may still reach the bike.
    mutating func finished(now: Double) {
        if fromZero { lastAtZero = now }   // the bike left 0 during the write, so no later than now
        writing = false
        fromZero = false
        lastEnd = now
    }

    /// After .send, every tap is ignored until finished is called.
    mutating func step(from current: Int, up: Bool, now: Double) -> AssistStep {
        note(level: current, now: now)
        let target = up ? current + 1 : current - 1
        guard (0...4).contains(current), (0...4).contains(target) else { return .ignore }
        if writing { return .ignore }
        if let t = lastEnd, now - t < Self.minGap { return .ignore }
        if target == 4, let z = lastAtZero, now - z < Self.lockGuard {
            return .refuse("Wait a few seconds before +4. Going from 0 to +4 within 4 seconds at a stop locks the bike.")
        }
        writing = true
        fromZero = current == 0
        return .send(target)
    }
}

// MARK: - Late answers

/// Writes that got no answer in time. The answer can still come. The display answers writes in the order it got them,
/// so the next answer on a characteristic belongs to the oldest of these, not to a newer write.
struct UnansweredWrites<Write> {
    private var waiting: [(characteristic: String, write: Write)] = []

    mutating func add(_ write: Write, to characteristic: String) {
        waiting.append((characteristic: characteristic, write: write))
    }

    /// The late write this answer belongs to. nil: the answer is for the write that is open now.
    mutating func answered(on characteristic: String) -> Write? {
        guard let i = waiting.firstIndex(where: { $0.characteristic == characteristic }) else { return nil }
        return waiting.remove(at: i).write
    }

    /// The connection is over, so no answer will come any more. Returns the writes that never got one.
    mutating func end() -> [Write] {
        let writes = waiting.map { $0.write }
        waiting.removeAll()
        return writes
    }
}
