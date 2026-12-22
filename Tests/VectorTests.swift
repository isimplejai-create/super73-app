import XCTest

// Checks the Swift protocol logic against reference/vectors.json, which the Python reference
// (reference/protocol_ref.py) generates. Same numbers on both sides.

private struct Vectors: Decodable {
    struct Control: Decodable { let light: Int; let assist: Int; let mode: Int; let hex: String? }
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
    struct Probe: Decodable { let g: [Double]; let pitch: Double; let lean: Double }
    struct Cal: Decodable {
        let g0: [Double]; let gLift: [Double]; let gyro: [Double]; let ok: Bool
        let axis: [Double]?; let sign: Double?; let reason: String
        let probe: [Probe]?; let omega: [Double]?; let rate: Double?
    }
    struct FilterStep: Decodable { let dt: Double; let rate: Double; let acc: Double }
    struct Filter: Decodable { let start: Double; let steps: [FilterStep]; let pitch: [Double]; let rate: [Double] }
    struct LawSettings: Decodable { let limit: Double; let band: Double; let lookUp: Double; let lookDown: Double; let cmax: Double }
    struct LawStep: Decodable { let t: Double; let pitch: Double; let rate: Double }
    struct Law: Decodable { let settings: LawSettings; let steps: [LawStep]; let levels: [Int]; let c: [Double] }
    struct EncStep: Decodable { let t: Double; let k: Int }
    struct Enc: Decodable { let steps: [EncStep]; let codes: [Int] }
    struct SafetyStep: Decodable { let now: Double; let lastMotion: Double; let pitch: Double; let lean: Double }
    struct Safety: Decodable { let steps: [SafetyStep]; let results: [String] }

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
    let calibration: [Cal]
    let pitchFilter: Filter
    let controlLaw: [Law]
    let encoder: Enc
    let safety: Safety
}

final class VectorTests: XCTestCase {
    private static var cached: Vectors?

    private func vectors() throws -> Vectors {
        if let v = Self.cached { return v }
        let bundle = Bundle(for: VectorTests.self)
        guard let url = bundle.url(forResource: "vectors", withExtension: "json") else {
            XCTFail("vectors.json is not in the test bundle")
            throw NSError(domain: "vectors", code: 1)
        }
        let v = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        Self.cached = v
        return v
    }

    private func bytes(_ hex: String) -> [UInt8] { BikeProtocol.bytes(fromHex: hex) ?? [] }

    func testControlPackets() throws {
        let v = try vectors()
        XCTAssertFalse(v.controlPackets.isEmpty)
        for c in v.controlPackets {
            let p = try BikeProtocol.controlPacket(light: c.light == 1, assist: c.assist, mode: c.mode)
            XCTAssertEqual(BikeProtocol.hex(p, separator: ""), c.hex)
        }
        for c in v.controlRejects {
            XCTAssertThrowsError(try BikeProtocol.controlPacket(light: c.light == 1, assist: c.assist, mode: c.mode))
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
            case .r340: XCTAssertEqual(v.status, "r340", "\(v.value)")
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

    func testCalibration() throws {
        for c in try vectors().calibration {
            let result = MountMath.learnAxis(level: Vec3(c.g0), lifted: Vec3(c.gLift), gyroIntegral: Vec3(c.gyro))
            switch result {
            case let .success(learned):
                XCTAssertTrue(c.ok)
                guard let axis = c.axis, let sign = c.sign else { XCTFail("vector has no axis"); continue }
                XCTAssertEqual(learned.axis.x, axis[0], accuracy: 1e-9)
                XCTAssertEqual(learned.axis.y, axis[1], accuracy: 1e-9)
                XCTAssertEqual(learned.axis.z, axis[2], accuracy: 1e-9)
                XCTAssertEqual(learned.sign, sign)
                for p in c.probe ?? [] {
                    XCTAssertEqual(MountMath.accelPitch(level: Vec3(c.g0), axis: learned.axis, gravity: Vec3(p.g)), p.pitch, accuracy: 1e-9)
                    XCTAssertEqual(MountMath.lean(axis: learned.axis, gravity: Vec3(p.g)), p.lean, accuracy: 1e-9)
                }
                if let w = c.omega, let rate = c.rate {
                    XCTAssertEqual(MountMath.pitchRate(axis: learned.axis, sign: learned.sign, omegaDeg: Vec3(w)), rate, accuracy: 1e-9)
                }
            case let .failure(err):
                XCTAssertFalse(c.ok)
                let name: String
                switch err {
                case .tilt:
                    name = "tilt"
                case .gyro:
                    name = "gyro"
                case .axis:
                    name = "axis"
                }
                XCTAssertEqual(name, c.reason)
            }
        }
    }

    func testPitchFilter() throws {
        let f = try vectors().pitchFilter
        var filter = PitchFilter()
        filter.reset(pitch: f.start)
        for (i, s) in f.steps.enumerated() {
            filter.update(dt: s.dt, rawRate: s.rate, accelAngle: s.acc)
            XCTAssertEqual(filter.pitch, f.pitch[i], accuracy: 1e-9, "step \(i)")
            XCTAssertEqual(filter.rate, f.rate[i], accuracy: 1e-9, "step \(i)")
        }
    }

    func testControlLaw() throws {
        for (n, scen) in try vectors().controlLaw.enumerated() {
            let s = scen.settings
            var law = ControlLaw(limit: s.limit, band: s.band, lookUp: s.lookUp, lookDown: s.lookDown, cmax: s.cmax)
            for (i, st) in scen.steps.enumerated() {
                let k = law.step(t: st.t, pitch: st.pitch, rate: st.rate)
                XCTAssertEqual(k, scen.levels[i], "scenario \(n) step \(i)")
                XCTAssertEqual(law.c, scen.c[i], accuracy: 1e-12, "scenario \(n) step \(i)")
            }
        }
    }

    func testEncoder() throws {
        let e = try vectors().encoder
        var enc = CodeEncoder()
        for (i, st) in e.steps.enumerated() {
            XCTAssertEqual(enc.next(t: st.t, level: st.k), e.codes[i], "step \(i)")
        }
    }

    func testSafety() throws {
        let s = try vectors().safety
        var m = SafetyMonitor()
        for (i, st) in s.steps.enumerated() {
            let r = m.evaluate(now: st.now, lastMotion: st.lastMotion, pitch: st.pitch, lean: st.lean)
            let name: String
            switch r {
            case .ok:
                name = "ok"
            case .zero:
                name = "zero"
            case .latch:
                name = "latch"
            }
            XCTAssertEqual(name, s.results[i], "step \(i)")
        }
    }
}
