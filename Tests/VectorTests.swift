import XCTest

// Checks the Swift protocol logic against reference/vectors.json, which the Python reference
// (reference/protocol_ref.py) generates, and the wheelie logic against reference/page_trace.json, which holds
// the answers of the r341 page's own code.

private struct Vectors: Decodable {
    struct Control: Decodable { let light: Int?; let assist: Int?; let mode: Int?; let hex: String? }
    struct Auth: Decodable { let challenge: String; let key: String; let response: String }
    struct HexKey: Decodable { let text: String; let key: String? }
    struct Record: Decodable {
        let hex: String; let kind: String
        let assist: Int?; let light: Bool?; let mode: Int?
        let meters: Int?; let km: Int?; let kmh: Double?; let percent: Int?
        let controller: UInt32?; let bms: UInt32?; let stm: Int?; let variant: Int?; let id: Int?
    }
    struct Version: Decodable { let value: UInt32; let status: String; let number: Int }
    struct UnitV: Decodable { let kmh: Double; let mph: Double }
    struct Mps: Decodable { let mps: Double; let kmh: Double; let mph: Double }
    struct Meters: Decodable { let m: Double; let mi: Double; let km: Double }
    struct Hav: Decodable { let lat1: Double; let lon1: Double; let lat2: Double; let lon2: Double; let meters: Double }
    struct Distance: Decodable { let fixes: [[Double]]; let steps: [Double]; let total: Double }
    struct EnergyEvent: Decodable { let type: String; let level: Int?; let miles: Double?; let pct: Int? }
    struct EnergyRange: Decodable { let level: Int; let pct: Int; let miles: Double? }
    struct Energy: Decodable { let events: [EnergyEvent]; let whPerMile: [Double?]; let overall: Double?; let range: [EnergyRange] }
    /// done: when the last level write was over, if that was since the tap before. ok: the bike took the level.
    struct Tap: Decodable { let now: Double; let level: Int; let up: Bool; let result: String; let done: Double?; let ok: Bool? }

    let controlPackets: [Control]
    let controlRejects: [Control]
    let auth: [Auth]
    let hexKeys: [HexKey]
    let records: [Record]
    let versions: [Version]
    let units: [UnitV]
    let mps: [Mps]
    let meters: [Meters]
    let haversine: [Hav]
    let distance: Distance
    let energy: Energy
    let assistSteps: [Tap]
}

private struct PageTrace: Decodable {
    struct Frame: Decodable { let light: Int?; let code: Int?; let hex: String }
    struct Gate: Decodable { let value: UInt32; let gate: String }
    struct Level: Decodable { let c: Double; let prev: Int?; let full: Bool; let k: Int }
    struct Ground: Decodable { let limit: Int; let kmax: Int; let percent: Int }
    struct LawStep: Decodable {
        let now: Double; let last: Double?; let pitch: Double; let rate: Double; let lean: Double
        let k: Int; let stop: Bool; let latch: Bool; let fault: Bool
    }
    struct LawRun: Decodable { let limit: Double; let kmax: Int; let steps: [LawStep] }
    struct Poll: Decodable { let t: Double; let k: Int; let event: String; let code: Int? }
    struct Sample: Decodable { let acc: [Double]; let omega: [Double]; let dt: Double }
    struct RideStep: Decodable {
        let acc: [Double]; let omega: [Double]; let dt: Double
        let pitch: Double; let rate: Double; let lean: Double
    }
    struct Cal: Decodable {
        let g0: [Double]; let g1: [Double]; let gyro: [Double]; let samples: [Sample]; let reason: String
        let axis: [Double]?; let sign: Double?; let lift: Double?; let axisErr: Double?; let pitch: Double?
        let ride: [RideStep]?
    }

    let wzCodes: [Int]
    let frames: [Frame]
    let versions: [Gate]
    let levels: [Level]
    let ground: [Ground]
    let law: [LawRun]
    let sender: [Poll]
    let calibration: [Cal]
}

private func loadJSON<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
    let bundle = Bundle(for: VectorTests.self)
    let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json"), "\(name).json is not in the test bundle")
    return try JSONDecoder().decode(type, from: Data(contentsOf: url))
}

final class VectorTests: XCTestCase {
    private func vectors() throws -> Vectors { try loadJSON(Vectors.self, "vectors") }

    private func bytes(_ hex: String) -> [UInt8] { BikeProtocol.bytes(fromHex: hex) ?? [] }

    func testControlPackets() throws {
        let v = try vectors()
        XCTAssertFalse(v.controlPackets.isEmpty)
        for c in v.controlPackets {
            let p = try BikeProtocol.controlPacket(light: c.light.map { $0 == 1 }, assist: c.assist, mode: c.mode)
            XCTAssertEqual(BikeProtocol.hex(p, separator: ""), c.hex)
        }
        for c in v.controlRejects {
            XCTAssertThrowsError(try BikeProtocol.controlPacket(light: c.light.map { $0 == 1 }, assist: c.assist, mode: c.mode))
        }
    }

    func testAuth() throws {
        for a in try vectors().auth {
            let r = try BikeProtocol.authResponse(challenge: bytes(a.challenge), key: bytes(a.key))
            XCTAssertEqual(BikeProtocol.hex(r, separator: ""), a.response)
        }
    }

    func testHexKeys() throws {
        for k in try vectors().hexKeys {
            let parsed = BikeProtocol.parseHexKey(k.text)
            XCTAssertEqual(parsed.map { BikeProtocol.hex($0, separator: "") }, k.key, "text: \(k.text)")
        }
    }

    func testRecords() throws {
        for r in try vectors().records {
            let d = BikeProtocol.decode(bytes(r.hex))
            XCTAssertEqual(d.kind, r.kind, r.hex)
            switch d {
            case let .state(assist, light, mode):
                XCTAssertEqual(assist, r.assist); XCTAssertEqual(light, r.light); XCTAssertEqual(mode, r.mode)
            case let .odometer(meters): XCTAssertEqual(meters, r.meters)
            case let .range(km): XCTAssertEqual(km, r.km)
            case let .speed(kmh): XCTAssertEqual(kmh, r.kmh ?? -1, accuracy: 1e-12)
            case let .battery(pct): XCTAssertEqual(pct, r.percent)
            case let .versions(controller, bms): XCTAssertEqual(controller, r.controller); XCTAssertEqual(bms, r.bms)
            case let .display(stm, variant): XCTAssertEqual(stm, r.stm); XCTAssertEqual(variant, r.variant)
            case let .unknown(id): XCTAssertEqual(Int(id), r.id)
            case .invalid: break
            }
        }
    }

    func testVersions() throws {
        for v in try vectors().versions {
            switch BikeProtocol.controllerVersionStatus(v.value) {
            case let .accepted(n): XCTAssertEqual(v.status, "accepted", "\(v.value)"); XCTAssertEqual(n, v.number)
            case let .other(n): XCTAssertEqual(v.status, "other", "\(v.value)"); XCTAssertEqual(n, v.number)
            case let .unknown(x): XCTAssertEqual(v.status, "unknown", "\(v.value)"); XCTAssertEqual(Int(x), v.number)
            }
        }
    }

    func testUnits() throws {
        let v = try vectors()
        for u in v.units { XCTAssertEqual(Units.kmhToMph(u.kmh), u.mph, accuracy: 1e-12) }
        for u in v.mps {
            XCTAssertEqual(Units.mpsToKmh(u.mps), u.kmh, accuracy: 1e-12)
            XCTAssertEqual(Units.mpsToMph(u.mps), u.mph, accuracy: 1e-12)
        }
        for u in v.meters {
            XCTAssertEqual(Units.metersToMiles(u.m), u.mi, accuracy: 1e-9)
            XCTAssertEqual(Units.metersToKm(u.m), u.km, accuracy: 1e-9)
        }
        for h in v.haversine {
            XCTAssertEqual(Units.haversineMeters(lat1: h.lat1, lon1: h.lon1, lat2: h.lat2, lon2: h.lon2), h.meters, accuracy: 1e-6)
        }
    }

    func testDistance() throws {
        let d = try vectors().distance
        var acc = DistanceAccumulator()
        for (i, f) in d.fixes.enumerated() {
            XCTAssertEqual(acc.add(lat: f[0], lon: f[1], accuracy: f[2]), d.steps[i], accuracy: 1e-6, "fix \(i)")
        }
        XCTAssertEqual(acc.total, d.total, accuracy: 1e-6)
    }

    func testEnergy() throws {
        let e = try vectors().energy
        var est = EnergyEstimator()
        for ev in e.events {
            if ev.type == "dist" { est.addDistance(level: ev.level ?? 0, miles: ev.miles ?? 0) }
            else { est.soc(ev.pct ?? 0) }
        }
        for i in 0..<5 {
            if let want = e.whPerMile[i] {
                XCTAssertEqual(est.whPerMile(level: i) ?? -1, want, accuracy: 1e-9)
            } else {
                XCTAssertNil(est.whPerMile(level: i))
            }
        }
        if let o = e.overall { XCTAssertEqual(est.overallWhPerMile ?? -1, o, accuracy: 1e-9) } else { XCTAssertNil(est.overallWhPerMile) }
        for r in e.range {
            if let want = r.miles {
                XCTAssertEqual(est.rangeMiles(level: r.level, percent: r.pct) ?? -1, want, accuracy: 1e-9)
            } else {
                XCTAssertNil(est.rangeMiles(level: r.level, percent: r.pct))
            }
        }
    }

    func testAssistSteps() throws {
        var stepper = AssistStepper()
        var written: Int? = nil
        for (i, tap) in try vectors().assistSteps.enumerated() {
            if let done = tap.done {
                if tap.ok == true, let n = written { stepper.note(level: n, now: done) }
                stepper.finished(now: done)
            }
            let result: String
            switch stepper.step(from: tap.level, up: tap.up, now: tap.now) {
            case let .send(n):
                result = "\(n)"
                written = n
            case .ignore:
                result = "ignore"
            case .refuse:
                result = "refuse"
            }
            XCTAssertEqual(result, tap.result, "tap \(i)")
        }
    }
}

/// The Swift port against the answers of wheelie-assist.html's own code.
final class PageTests: XCTestCase {
    private func page() throws -> PageTrace { try loadJSON(PageTrace.self, "page_trace") }

    func testFrames() throws {
        for f in try page().frames {
            let p = try BikeProtocol.controlPacket(light: f.light.map { $0 == 1 }, assist: nil, mode: f.code)
            XCTAssertEqual(BikeProtocol.hex(p, separator: ""), f.hex)
        }
    }

    func testVersionGate() throws {
        for v in try page().versions {
            let gate: String
            switch BikeProtocol.controllerVersionStatus(v.value) {
            case .accepted: gate = "ok"
            case .other: gate = "refuse"
            case .unknown: gate = "ask"
            }
            XCTAssertEqual(gate, v.gate, "\(v.value)")
        }
    }

    /// wz_codes.json: 2 s at level 3, polled every 10 ms, writes acknowledged after 20 ms, one code per 50 ms.
    func testPageCodes() throws {
        var sender = CodeSender()
        var slots: [Int] = []
        var held = -1
        var ackAt: Int? = nil
        for t in stride(from: 0, to: 2000, by: 10) {
            if let a = ackAt, t >= a {
                sender.acknowledged()
                ackAt = nil
            }
            if let code = sender.next(level: 3, now: Double(t)) {
                held = code
                ackAt = t + 20
            }
            if t % 50 == 0 { slots.append(held) }
        }
        XCTAssertEqual(slots, try page().wzCodes)
    }

    func testLevelRule() throws {
        for v in try page().levels {
            XCTAssertEqual(LevelRule.level(v.c, previous: v.prev, full: v.full), v.k, "c \(v.c)")
        }
    }

    func testGroundPower() throws {
        for v in try page().ground {
            XCTAssertEqual(ControlLaw.groundPercent(WheelieSettings(limitDeg: v.limit, maxEighths: v.kmax)), v.percent)
        }
    }

    func testLaw() throws {
        for run in try page().law {
            var law = ControlLaw(limit: run.limit, maxEighths: run.kmax)
            for (i, s) in run.steps.enumerated() {
                let r = law.step(now: s.now, lastMotion: s.last, pitch: s.pitch, rate: s.rate, lean: s.lean)
                let place = "limit \(run.limit) max \(run.kmax) step \(i)"
                XCTAssertEqual(r.level, s.k, place)
                XCTAssertEqual(r.stop, s.stop, place)
                XCTAssertEqual(law.latched, s.latch, place)
                XCTAssertEqual(law.fault, s.fault, place)
            }
        }
    }

    func testSender() throws {
        var sender = CodeSender()
        for p in try page().sender {
            if p.event == "ack" { sender.acknowledged() }
            if p.event == "fail" { sender.failed() }
            XCTAssertEqual(sender.next(level: p.k, now: p.t), p.code, "t \(p.t)")
        }
    }

    func testCalibrationAndFilter() throws {
        for (i, c) in try page().calibration.enumerated() {
            let samples = c.samples.map { LiftSample(acceleration: Vec3($0.acc), omega: Vec3($0.omega), dt: $0.dt) }
            let result = MountMath.calibrate(level: Vec3(c.g0), lifted: Vec3(c.g1), gyro: Vec3(c.gyro), samples: samples)
            switch result {
            case let .failure(e):
                XCTAssertEqual("\(e)", c.reason, "case \(i)")
            case let .success(cal):
                XCTAssertEqual(c.reason, "", "case \(i)")
                let axis = try XCTUnwrap(c.axis)
                XCTAssertEqual(cal.axis.x, axis[0], accuracy: 1e-9)
                XCTAssertEqual(cal.axis.y, axis[1], accuracy: 1e-9)
                XCTAssertEqual(cal.axis.z, axis[2], accuracy: 1e-9)
                XCTAssertEqual(cal.sign, try XCTUnwrap(c.sign))
                XCTAssertEqual(cal.lift, try XCTUnwrap(c.lift), accuracy: 1e-6)
                XCTAssertEqual(cal.axisError, try XCTUnwrap(c.axisErr), accuracy: 1e-6)
                XCTAssertEqual(cal.pitch, try XCTUnwrap(c.pitch), accuracy: 1e-6)
                try checkRide(c.ride ?? [], cal, "case \(i)")
            }
        }
    }

    private func checkRide(_ ride: [PageTrace.RideStep], _ cal: MountCalibration, _ name: String) throws {
        XCTAssertFalse(ride.isEmpty, name)
        var filter = PitchFilter()
        filter.reset(pitch: cal.pitch)
        for r in ride {
            let acc = Vec3(r.acc)
            filter.update(dt: r.dt, rawRate: MountMath.pitchRate(axis: cal.axis, sign: cal.sign, omegaDeg: Vec3(r.omega)),
                          accelAngle: MountMath.accelPitch(level: cal.level, axis: cal.axis, acceleration: acc))
            XCTAssertEqual(filter.pitch, r.pitch, accuracy: 1e-6, name)
            XCTAssertEqual(filter.rate, r.rate, accuracy: 1e-6, name)
            XCTAssertEqual(MountMath.lean(axis: cal.axis, gravity: acc), r.lean, accuracy: 1e-6, name)
        }
    }
}
