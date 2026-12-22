import XCTest

// Hand-written checks that do not depend on vectors.json (documented packets, safety properties).

final class ProtocolTests: XCTestCase {
    func testDocumentedControlPacket() throws {
        // ble_protocol.md example (lights on, assist 3, mode 1) with the session marker the working apps send.
        let p = try BikeProtocol.controlPacket(light: true, assist: 3, mode: 1)
        XCTAssertEqual(p, [0x00, 0xD1, 0x01, 0x03, 0x01, 0x01, 0, 0, 0, 0])
    }

    func testControlPacketNeverHasFillers() throws {
        for light in [false, true] {
            for a in 0...4 {
                for m in 0...11 {
                    let p = try BikeProtocol.controlPacket(light: light, assist: a, mode: m)
                    XCTAssertEqual(p.count, 10)
                    XCTAssertFalse(p.contains(0xFF))
                }
            }
        }
        XCTAssertThrowsError(try BikeProtocol.controlPacket(light: false, assist: 5, mode: 0))
        XCTAssertThrowsError(try BikeProtocol.controlPacket(light: false, assist: 0, mode: 12))
    }

    func testDocumentedRecords() {
        XCTAssertEqual(BikeProtocol.decode([0x02, 0x02, 0x00, 0x42, 0x00, 0x00, 0x47, 0x35, 0x00, 0x00]), .odometer(meters: 1_363_900))
        XCTAssertEqual(BikeProtocol.decode([0x02, 0x03, 0, 0, 0, 0, 0, 0, 0x39, 0]), .range(km: 57))
        XCTAssertEqual(BikeProtocol.decode([0x03, 0x00, 3, 1, 1, 1, 0, 0, 0, 0]), .state(assist: 3, light: true, mode: 1))
        XCTAssertEqual(BikeProtocol.decode([0x03, 0x00]), .invalid)
    }

    func testAuthDefaultKey() throws {
        let c = [UInt8](0..<20)
        let r = try BikeProtocol.authResponse(challenge: c, key: BikeProtocol.defaultKey)
        XCTAssertEqual(r.count, 20)
        XCTAssertThrowsError(try BikeProtocol.authResponse(challenge: [1, 2, 3], key: BikeProtocol.defaultKey))
    }

    func testLawLevelGround() {
        for (pct, top) in [(50, 4), (62, 4), (75, 6), (88, 7), (100, 8)] {
            var s = WheelieSettings()
            s.maxPowerPct = pct
            var law = ControlLaw(settings: s)
            XCTAssertEqual(law.step(t: 0, pitch: 0, rate: 0), top, "max \(pct) %")
        }
    }

    func testLawNoPowerAtLimitAndLatch() {
        var law = ControlLaw(limit: 16, band: 12, lookUp: 0.3, lookDown: 0.15, cmax: 1)
        XCTAssertEqual(law.step(t: 0, pitch: 16, rate: 0), 0)
        XCTAssertEqual(law.step(t: 0.05, pitch: 23, rate: 0), 0)
        XCTAssertTrue(law.latched)
        XCTAssertEqual(law.step(t: 0.10, pitch: 5, rate: 0), 0)
        XCTAssertEqual(law.step(t: 0.45, pitch: 5, rate: 0), 0)   // clears on this tick, still 0
        XCTAssertFalse(law.latched)
        XCTAssertEqual(law.step(t: 0.50, pitch: 0, rate: 0), 8)
    }

    func testTopSnapAfterFade() {
        var law = ControlLaw(limit: 16, band: 12, lookUp: 0.3, lookDown: 0.15, cmax: 0.5)
        XCTAssertEqual(law.step(t: 0, pitch: 0, rate: 0), 4)
        XCTAssertEqual(law.step(t: 0.05, pitch: 12, rate: 0), 1)
        XCTAssertEqual(law.step(t: 0.10, pitch: 0, rate: 0), 4)
    }

    /// The r340 controller takes the lower of the last two distinct codes. Whatever the encoder sends, that
    /// view must never be above a level the law asked for in the last few ticks, and a fall acts at once.
    func testEncoderThroughControllerRule() {
        var enc = CodeEncoder()
        var rng = SystemRandomNumberGenerator()
        var cur: Int? = nil, prev: Int? = nil
        var history: [Int] = []
        var k = 5
        for i in 0..<5000 {
            if Int.random(in: 0..<10, using: &rng) == 0 { k = Int.random(in: 0...8, using: &rng) }
            let code = enc.next(t: Double(i) * 0.05, level: k)
            XCTAssertTrue(code == k + 2 || code == k + 3)
            if code != cur { prev = cur; cur = code }
            history.append(k)
            if let c = cur, let p = prev {
                let seen = min(c, p) - 2
                let recent = history.suffix(5).max() ?? 8
                XCTAssertLessEqual(seen, recent)
                if history.count >= 2 && history[history.count - 1] < history[history.count - 2] {
                    XCTAssertEqual(seen, k)
                }
            }
        }
    }

    func testCalibrationAnyMount() {
        // Portrait phone, pitch about device x. Device turns +20 degrees: gravity in the device frame turns -20.
        let g0 = Vec3(0, -1, 0)
        let ax = Vec3(1, 0, 0)
        let r = 20.0 * Double.pi / 180
        let gLift = Vec3(0, -cos(r), sin(r))  // rotation of g0 by -20 degrees about +x
        switch MountMath.learnAxis(level: g0, lifted: gLift, gyroIntegral: ax * 20) {
        case let .success(l):
            XCTAssertEqual(MountMath.accelPitch(level: g0, axis: l.axis, gravity: gLift), 20, accuracy: 1e-9)
            XCTAssertEqual(MountMath.pitchRate(axis: l.axis, sign: l.sign, omegaDeg: ax * 30), 30, accuracy: 1e-9)
        case let .failure(e):
            XCTFail("calibration failed: \(e)")
        }
    }

    func testArmingBlockers() {
        let ok = ArmingInputs(signedIn: true, versionOK: true, calibrated: true, screenAwake: true, foreground: true,
                              steadyLevelSeconds: 1.2, motionHz: 100, medianAckMs: 40)
        XCTAssertTrue(Arming.blockers(ok).isEmpty)
        var bad = ok
        bad.versionOK = false
        bad.medianAckMs = nil
        XCTAssertEqual(Arming.blockers(bad).count, 2)
    }

    func testEnergyEstimate() {
        var e = EnergyEstimator()
        e.soc(80)
        e.addDistance(level: 2, miles: 0.3)
        e.soc(79)
        e.addDistance(level: 2, miles: 1.0)
        e.soc(77)
        XCTAssertEqual(e.whPerMile(level: 2) ?? -1, 17.0, accuracy: 1e-9)
        XCTAssertEqual(e.rangeMiles(level: 2, percent: 50) ?? -1, 25.0, accuracy: 1e-9)
    }
}
