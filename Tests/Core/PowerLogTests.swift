import XCTest

final class PowerLogTests: XCTestCase {
    /// Record 0401 as the bike sends it: ID, then millivolts and milliamps, low byte first.
    private func frame(mV: UInt32, mA: Int32, id: [UInt8] = [0x04, 0x01]) -> [UInt8] {
        let v = withUnsafeBytes(of: mV.littleEndian) { [UInt8]($0) }
        let a = withUnsafeBytes(of: mA.littleEndian) { [UInt8]($0) }
        return id + v + a
    }

    private func sample(_ t: Double, amps: Double = 1, volts: Double = 50) -> PowerSample {
        PowerSample(t: t, mV: Int((volts * 1000).rounded()), mA: -Int((amps * 1000).rounded()))
    }

    private func log(_ samples: [PowerSample]) -> PowerLog {
        var log = PowerLog()
        for s in samples { XCTAssertTrue(log.add(s)) }
        return log
    }

    private func times(_ runs: [[PowerSample]]) -> [[Double]] { runs.map { $0.map(\.t) } }

    // MARK: decode and text

    func testDecodesVoltsAmpsAndWatts() throws {
        let bytes: [UInt8] = [0x04, 0x01, 0xCC, 0xBF, 0x00, 0x00, 0x9C, 0x9B, 0xFF, 0xFF]  // 49100 mV, -25700 mA
        XCTAssertEqual(bytes, frame(mV: 49100, mA: -25700))
        let s = try XCTUnwrap(PowerLog.decode(bytes, t: 12.5))
        XCTAssertEqual(s, PowerSample(t: 12.5, mV: 49100, mA: -25700))
        XCTAssertEqual(s.volts, 49.1, accuracy: 1e-9)
        XCTAssertEqual(s.amps, 25.7, accuracy: 1e-9)
        XCTAssertEqual(s.watts, 1261.87, accuracy: 1e-9)
        XCTAssertFalse(s.isUnderFloor)
        XCTAssertFalse(s.isCharging)
        XCTAssertEqual(PowerSeries.amps.text(s), "25.7")
        XCTAssertEqual(PowerSeries.watts.text(s), "1262")
        XCTAssertEqual(PowerSeries.volts.text(s), "49.1")
    }

    func testZeroMilliampsIsUnderTheFloor() throws {
        let s = try XCTUnwrap(PowerLog.decode(frame(mV: 53720, mA: 0), t: 0))
        XCTAssertTrue(s.isUnderFloor)
        XCTAssertFalse(s.isCharging)
        XCTAssertEqual(PowerSeries.amps.text(s), "under 0.3 A")
        XCTAssertEqual(PowerSeries.watts.text(s), "0")
    }

    func testPositiveMilliampsIsCharging() throws {
        let s = try XCTUnwrap(PowerLog.decode(frame(mV: 54000, mA: 2000), t: 0))
        XCTAssertTrue(s.isCharging)
        XCTAssertFalse(s.isUnderFloor)
        XCTAssertEqual(s.amps, -2, accuracy: 1e-9)
        XCTAssertEqual(PowerSeries.amps.text(s), "charging 2.0 A")
        XCTAssertEqual(PowerSeries.watts.text(s), "-108")
    }

    func testWrongLengthOrIDIsNotAReading() {
        let good = frame(mV: 49100, mA: -25700)
        XCTAssertNil(PowerLog.decode(Array(good.dropLast()), t: 0))
        XCTAssertNil(PowerLog.decode(good + [0], t: 0))
        XCTAssertNil(PowerLog.decode([], t: 0))
        XCTAssertNil(PowerLog.decode(frame(mV: 49100, mA: -25700, id: [0x04, 0x02]), t: 0))
        XCTAssertNil(PowerLog.decode(frame(mV: 49100, mA: -25700, id: [0x03, 0x01]), t: 0))
    }

    func testSeriesNamesScalesAndLimit() {
        let s = sample(0, amps: 10, volts: 50)
        XCTAssertEqual(PowerSeries.allCases, [.amps, .watts, .volts])
        XCTAssertEqual(PowerSeries.allCases.map { $0.value(s) }, [10, 500, 50])
        XCTAssertEqual(PowerSeries.allCases.map(\.unit), ["A", "W", "V"])
        XCTAssertEqual(PowerSeries.allCases.map(\.label), ["Battery amps", "Battery watts", "Battery volts"])
        XCTAssertEqual(PowerSeries.allCases.map(\.range), [0...58, 0...2800, 44...56])
        XCTAssertEqual(PowerSeries.allCases.map(\.limit), [50, nil, nil])
    }

    func testFullTextCarriesItsUnitExactlyOnce() {
        let giving = PowerSample(t: 0, mV: 49100, mA: -25700)
        XCTAssertEqual(PowerSeries.allCases.map { $0.full(giving) }, ["25.7 A", "1262 W", "49.1 V"])
        let resting = PowerSample(t: 0, mV: 53720, mA: 0)
        XCTAssertEqual(PowerSeries.allCases.map { $0.full(resting) }, ["under 0.3 A", "0 W", "53.7 V"])
        let charging = PowerSample(t: 0, mV: 54000, mA: 2000)
        XCTAssertEqual(PowerSeries.allCases.map { $0.full(charging) }, ["charging 2.0 A", "-108 W", "54.0 V"])
    }

    // MARK: the log

    func testAGapOfThreeSecondsSplitsTheLine() {
        let under = log([sample(10), sample(12.99)])
        XCTAssertEqual(times(under.runs(from: 0, to: 100)), [[10, 12.99]])
        let exactly = log([sample(10), sample(13), sample(14)])
        XCTAssertEqual(times(exactly.runs(from: 0, to: 100)), [[10], [13, 14]])
    }

    func testRunsKeepOnlyTheAskedSpan() {
        let l = log([sample(1), sample(2), sample(3), sample(4)])
        XCTAssertEqual(times(l.runs(from: 2, to: 3)), [[2, 3]])
        XCTAssertEqual(times(l.runs(from: 5, to: 9)), [])
        XCTAssertEqual(times(PowerLog().runs(from: 0, to: 9)), [])
    }

    func testAReadingThatIsNotLaterIsRefused() {
        var l = log([sample(5, amps: 1)])
        XCTAssertFalse(l.add(sample(5, amps: 9)))
        XCTAssertFalse(l.add(sample(4, amps: 9)))
        XCTAssertEqual(l.runs(from: 0, to: 9), [[sample(5, amps: 1)]])
    }

    func testReadingsOlderThanKeepAreDropped() {
        var l = log([sample(0), sample(1), sample(2)])
        XCTAssertTrue(l.add(sample(91)))
        XCTAssertEqual(times(l.runs(from: 0, to: 100)), [[1, 2], [91]])
    }

    func testGlideGoesSmoothlyBetweenRealReadings() throws {
        let l = log([sample(10, amps: 10), sample(12, amps: 20)])
        XCTAssertEqual(l.glide(at: 10, series: .amps), 10)
        XCTAssertEqual(l.glide(at: 12, series: .amps), 20)
        XCTAssertEqual(try XCTUnwrap(l.glide(at: 11, series: .amps)), 15, accuracy: 1e-9)
        // smoothstep a quarter of the way: 0.25 * 0.25 * (3 - 0.5) = 0.15625
        XCTAssertEqual(try XCTUnwrap(l.glide(at: 10.5, series: .amps)), 11.5625, accuracy: 1e-9)
    }

    func testGlideNeverBridgesAGapOrMakesUpReadings() {
        let l = log([sample(10, amps: 10), sample(13, amps: 20), sample(14, amps: 30)])
        XCTAssertNil(l.glide(at: 9.9, series: .amps))
        XCTAssertEqual(l.glide(at: 10, series: .amps), 10)
        XCTAssertNil(l.glide(at: 11.5, series: .amps))
        XCTAssertEqual(l.glide(at: 13, series: .amps), 20)
        XCTAssertEqual(l.glide(at: 16.99, series: .amps), 30)
        XCTAssertNil(l.glide(at: 17, series: .amps))
        XCTAssertNil(PowerLog().glide(at: 0, series: .amps))
    }

    func testLatestGoesAwayAfterThreeSeconds() {
        let l = log([sample(9), sample(10)])
        XCTAssertEqual(l.latest(at: 12.99), sample(10))
        XCTAssertNil(l.latest(at: 13))
        XCTAssertNil(PowerLog().latest(at: 0))
    }

    func testLatestIsNotAReadingFromTheFuture() {
        let l = log([sample(10)])
        XCTAssertEqual(l.latest(at: 9), sample(10))
        XCTAssertNil(l.latest(at: 8.9))
    }

    func testPeakAndNearestLookOnlyInTheSpan() {
        let l = log([sample(1, amps: 40, volts: 48), sample(2, amps: 10, volts: 53), sample(3, amps: 30, volts: 50)])
        XCTAssertEqual(l.peak(from: 0, to: 9, series: .amps)?.t, 1)
        XCTAssertEqual(l.peak(from: 2, to: 9, series: .amps)?.t, 3)
        XCTAssertEqual(l.peak(from: 0, to: 9, series: .volts)?.t, 2)
        XCTAssertNil(l.peak(from: 4, to: 9, series: .amps))
        XCTAssertEqual(l.nearest(to: 2.4, from: 0, to: 9)?.t, 2)
        XCTAssertEqual(l.nearest(to: 2.6, from: 0, to: 9)?.t, 3)
        XCTAssertEqual(l.nearest(to: 0, from: 2, to: 9)?.t, 2)
        XCTAssertNil(l.nearest(to: 2, from: 4, to: 9))
    }

    // MARK: the recorded ride

    /// The ride's hardest pull, 52.9 A at 54 s, is older than `keep` by the end, so the log's peak is 49.5 A.
    func testReplayingTheMockupsRideLeavesAPeakOf49Point5Amps() throws {
        let rows = try CoreVectors.load("recording", as: [[Double]].self)
        var log = PowerLog()
        var highest = 0.0
        for row in rows {  // seconds, mph, volts, amps
            let bytes = frame(mV: UInt32((row[2] * 1000).rounded()), mA: -Int32((row[3] * 1000).rounded()))
            let s = try XCTUnwrap(PowerLog.decode(bytes, t: row[0]))
            XCTAssertTrue(log.add(s))
            highest = max(highest, s.amps)
        }
        XCTAssertEqual(highest, 52.9, accuracy: 1e-9)
        let peak = try XCTUnwrap(log.peak(from: 0, to: rows[rows.count - 1][0], series: .amps))
        XCTAssertEqual(peak.amps, 49.5, accuracy: 1e-9)
    }
}
