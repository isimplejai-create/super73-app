import XCTest

// Hand-written checks that do not depend on vectors.json (documented packets, safety rules).

final class ProtocolTests: XCTestCase {
    func testDocumentedControlPacket() throws {
        // ble_protocol.md example (lights on, assist 3, mode 1) with the session marker the working apps send.
        let p = try BikeProtocol.controlPacket(light: true, assist: 3, mode: 1)
        XCTAssertEqual(p, [0x00, 0xD1, 0x01, 0x03, 0x01, 0x01, 0, 0, 0, 0])
    }

    func testFieldsLeftAloneAreFF() throws {
        XCTAssertEqual(try BikeProtocol.controlPacket(light: true, assist: nil, mode: nil), [0x00, 0xD1, 1, 0xFF, 0xFF, 1, 0, 0, 0, 0])
        XCTAssertEqual(try BikeProtocol.controlPacket(light: nil, assist: 2, mode: nil), [0x00, 0xD1, 0xFF, 2, 0xFF, 1, 0, 0, 0, 0])
        XCTAssertEqual(try BikeProtocol.controlPacket(light: nil, assist: nil, mode: 0), [0x00, 0xD1, 0xFF, 0xFF, 0, 1, 0, 0, 0, 0])
        XCTAssertThrowsError(try BikeProtocol.controlPacket(light: false, assist: 5, mode: 0))
        XCTAssertThrowsError(try BikeProtocol.controlPacket(light: false, assist: 0, mode: 12))
        XCTAssertThrowsError(try BikeProtocol.controlPacket(light: false, assist: 255, mode: nil))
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

    func testFirstRideSettings() {
        let s = WheelieSettings()
        XCTAssertEqual(s.limitDeg, 10)
        XCTAssertEqual(s.maxPercent, 50)
        XCTAssertEqual(ControlLaw.groundPercent(s), 38)
        XCTAssertEqual(WheelieSettings(limitDeg: 11, maxEighths: 4).validated(), s)
        XCTAssertEqual(WheelieSettings(limitDeg: 34, maxEighths: 8).validated().limitDeg, 34)
        XCTAssertEqual(WheelieSettings(limitDeg: 36, maxEighths: 8).validated(), s)
    }

    func testNoPowerAtOrAboveTheLimit() {
        for eighths in WheelieSettings.maxChoices {
            for limit in stride(from: 6.0, through: 34.0, by: 2.0) {
                var law = ControlLaw(limit: limit, maxEighths: eighths)
                XCTAssertEqual(law.step(now: 0, lastMotion: 0, pitch: limit, rate: -200, lean: 0).level, 0)
            }
        }
    }

    /// The controller takes the lower of the last two different codes.
    func testFallActsAtOnce() {
        var sender = CodeSender()
        var codes: [Int] = []
        for i in 0..<20 {
            if let c = sender.next(level: i < 10 ? 6 : 2, now: Double(i) * 50) { codes.append(c) }
            sender.acknowledged()
        }
        XCTAssertEqual(codes.count, 20)
        XCTAssertEqual(codes[0], 8)
        XCTAssertEqual(codes[10], 4)
        XCTAssertFalse(codes.contains(0))
        XCTAssertFalse(codes.contains(1))
    }

    func testNoWriteWhileOneIsPending() {
        var sender = CodeSender()
        XCTAssertEqual(sender.next(level: 3, now: 0), 5)
        XCTAssertNil(sender.next(level: 0, now: 200))
        sender.acknowledged()
        XCTAssertEqual(sender.next(level: 0, now: 200), 2)
    }

    func testArmingBlockers() {
        let ok = ArmingInputs(signedIn: true, versionOK: true, calibrated: true, screenAwake: true, foreground: true,
                              motionFresh: true, steadyLevelMs: 1200, motionHz: 100, medianAckMs: 40)
        XCTAssertTrue(Arming.blockers(ok).isEmpty)
        var bad = ok
        bad.versionOK = false
        bad.medianAckMs = nil
        XCTAssertEqual(Arming.blockers(bad).count, 2)
    }

    /// No level write starts within 0.2 s after the previous one is over. This one takes 0.19 s.
    func testAssistGapCountsFromTheEndOfTheWrite() {
        var stepper = AssistStepper()
        XCTAssertEqual(stepper.step(from: 1, up: true, now: 2.0), .send(2))
        XCTAssertEqual(stepper.step(from: 1, up: true, now: 2.15), .ignore)   // still being written
        stepper.finished(now: 2.19)
        XCTAssertEqual(stepper.step(from: 2, up: true, now: 2.2), .ignore)    // 0.2 s after its start, 0.01 s after its end
        XCTAssertEqual(stepper.step(from: 2, up: true, now: 2.38), .ignore)
        XCTAssertEqual(stepper.step(from: 2, up: true, now: 2.4), .send(3))   // the ignored taps did not start the gap again
        XCTAssertEqual(stepper.step(from: 2, up: true, now: 5.0), .ignore)    // a write that never ends blocks every tap
    }

    /// What a build for r340 saved. Its confirmation must not count for r341, and nothing else may be lost.
    func testSettingsFromTheR340BuildStillLoad() throws {
        let key = String(repeating: "a5", count: 20)
        let saved = "{\"unit\":\"kmh\",\"keyHex\":\"\(key)\",\"wheelie\":{\"limitDeg\":14,\"maxEighths\":6},\"acknowledgedR340\":true}"
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(saved.utf8))
        XCTAssertEqual(s.unit, .kmh)
        XCTAssertEqual(s.keyHex, key)
        XCTAssertEqual(s.wheelie, WheelieSettings(limitDeg: 14, maxEighths: 6))
        XCTAssertFalse(s.acknowledgedR341)
    }

    func testSettingsSurviveSaving() throws {
        var s = AppSettings()
        s.unit = .kmh
        s.keyHex = String(repeating: "0f", count: 20)
        s.wheelie = WheelieSettings(limitDeg: 12, maxEighths: 5)
        s.acknowledgedR341 = true
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)), s)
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
