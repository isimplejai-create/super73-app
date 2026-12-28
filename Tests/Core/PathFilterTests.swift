import XCTest

/// Which GPS fixes become a ride's path, and where its line breaks.
final class PathFilterTests: XCTestCase {
    private func run(_ fixes: [GPSFix], from begin: Double = 0) -> [PathPoint] {
        var filter = PathFilter(from: begin)
        return fixes.compactMap { filter.accept($0, now: $0.t) }
    }

    private func spread(_ points: [PathPoint]) -> Double {
        points.map { MadeUp.start.meters(to: $0.spot) }.max() ?? 0
    }

    func testDistanceIsInMetres() {
        XCTAssertEqual(MadeUp.start.meters(to: MadeUp.spot(300, 400)), 500, accuracy: 0.1)
        XCTAssertEqual(MadeUp.start.meters(to: MadeUp.start), 0)
        XCTAssertFalse(Spot(lat: .nan, lon: 0).isValid)
        XCTAssertFalse(Spot(lat: 91, lon: 0).isValid)
        XCTAssertFalse(Spot(lat: 0, lon: 181).isValid)
    }

    func testAPlainRideIsOneLine() {
        let points = run((0...60).map { MadeUp.fix(Double($0), 8 * Double($0)) })
        XCTAssertEqual(points.count, 61)
        XCTAssertEqual(points.map(\.brk), [true] + Array(repeating: false, count: 60), "the first point has nothing before it")
        XCTAssertEqual(points[7].t, 7)
        XCTAssertEqual(points[7].mps, 8)
        XCTAssertEqual(points[7].spot, MadeUp.spot(56))
    }

    func testBadFixesAreLeftOut() {
        let good = MadeUp.fix(1, 0)
        for bad in [MadeUp.fix(2, 8, accuracy: 25.1), MadeUp.fix(2, 8, accuracy: -1), MadeUp.fix(2, 8, accuracy: .nan),
                    MadeUp.fix(2, .nan), MadeUp.fix(.nan, 8), MadeUp.fix(1, 8), MadeUp.fix(0.5, 8)] {
            XCTAssertEqual(run([good, bad]).count, 1, "\(bad)")
        }
        XCTAssertEqual(run([good, MadeUp.fix(2, 8, accuracy: 25), MadeUp.fix(3, 16, accuracy: 0)]).count, 3)
    }

    func testAnOldFixIsLeftOut() {
        var filter = PathFilter(from: 0)
        XCTAssertNil(filter.accept(MadeUp.fix(10, 0), now: 15.1))
        XCTAssertNotNil(filter.accept(MadeUp.fix(10, 0), now: 15))
    }

    /// The phone may first give a place it kept from before the ride.
    func testAFixFromBeforeTheRideIsLeftOut() {
        XCTAssertEqual(run([MadeUp.fix(98, 0), MadeUp.fix(100, 8), MadeUp.fix(101, 16)], from: 100).map(\.t), [100, 101])
    }

    func testUnknownSpeedIsKeptAsUnknown() {
        XCTAssertNil(run([MadeUp.fix(1, 0, mps: nil)])[0].mps)
    }

    func testStepsUnder3MetresAddUp() {
        let points = run((0...30).map { MadeUp.fix(Double($0), 1.01 * Double($0), mps: 1) })
        XCTAssertEqual(points.map(\.t), Array(stride(from: 0, through: 30, by: 3)))
    }

    // MARK: Standing

    func testStandingFor10MinutesDoesNotScribble() {
        var noise = MadeUp.Noise(), fixes = (0...20).map { MadeUp.fix(Double($0) - 20, 8 * Double($0) - 160) }
        for i in 1...600 { fixes.append(MadeUp.fix(Double(i), 6 * noise.next(), 6 * noise.next(), accuracy: 12, mps: 0)) }
        for i in 1...20 { fixes.append(MadeUp.fix(600 + Double(i), 8 * Double(i))) }
        let points = run(fixes, from: -30), standing = points.filter { $0.t > 0 && $0.t <= 600 }
        XCTAssertEqual(Set(standing.map(\.lat)).count, 1, "all in the one place where it stopped")
        XCTAssertEqual(Set(standing.map(\.lon)).count, 1)
        XCTAssertEqual(standing.count, 60, accuracy: 1, "a sign of life every 10 s")
        XCTAssertEqual(points.filter(\.brk).count, 1, "GPS was there all the time, so the line does not break")
    }

    func testStandingWithoutASpeedFromGPSStaysClose() {
        var noise = MadeUp.Noise()
        let points = run((0...600).map { MadeUp.fix(Double($0), 1.4 * noise.next(), 1.4 * noise.next(), mps: nil) })
        XCTAssertLessThan(spread(points), 5)
        XCTAssertLessThan(points.count, 80)
    }

    func testRollingAwaySlowlyFromAStandIsSeen() {
        // GPS says 0 for a while although the bike has long left the circle in which it could be.
        let points = run([MadeUp.fix(0, 0, mps: 0), MadeUp.fix(1, 4, mps: 0), MadeUp.fix(5, 6, mps: 0)])
        XCTAssertEqual(points.map(\.t), [0, 5])
    }

    // MARK: Gaps

    func testATunnelIsAGap() {
        var fixes = (0...10).map { MadeUp.fix(Double($0), 8 * Double($0)) }
        // In the tunnel only guesses from the network, then daylight.
        fixes += (11...50).map { MadeUp.fix(Double($0), 80, accuracy: 65) }
        fixes += (51...60).map { MadeUp.fix(Double($0), 8 * Double($0)) }
        let points = run(fixes)
        XCTAssertEqual(points.filter(\.brk).map(\.t), [0, 51])
        XCTAssertFalse(points.contains { $0.t > 10 && $0.t < 51 })
    }

    func testTenSecondsWithoutAFixAreNoGapAndMoreAre() {
        XCTAssertEqual(run([MadeUp.fix(0, 0), MadeUp.fix(10, 80)]).map(\.brk), [true, false])
        XCTAssertEqual(run([MadeUp.fix(0, 0), MadeUp.fix(10.1, 80)]).map(\.brk), [true, true])
    }

    func testAGapInTheSamePlaceIsStillAGap() {
        XCTAssertEqual(run([MadeUp.fix(0, 0), MadeUp.fix(60, 1), MadeUp.fix(61, 9)]).map(\.brk), [true, true, false])
    }

    func testAJumpIsLeftOutAndBreaksTheLine() {
        let points = run([MadeUp.fix(0, 0), MadeUp.fix(1, 8), MadeUp.fix(2, 400), MadeUp.fix(3, 24), MadeUp.fix(4, 32)])
        XCTAssertEqual(points.map(\.t), [0, 1, 3, 4])
        XCTAssertEqual(points.map(\.brk), [true, false, true, false])
    }

    func testAWrongFirstPlaceDoesNotStopThePath() {
        let points = run([MadeUp.fix(0, 900)] + (1...60).map { MadeUp.fix(Double($0), 8 * Double($0)) })
        XCTAssertGreaterThan(points.count, 30)
        XCTAssertTrue(points[1].brk, "no line from the wrong place")
        XCTAssertEqual(points.filter(\.brk).count, 2)
    }

    func testTwoFixesCloseInTimeAreNoJump() {
        XCTAssertEqual(run([MadeUp.fix(0, 0), MadeUp.fix(0.1, 9)]).map(\.brk), [true, false])
    }

    /// Noise, jumps, bad fixes and tunnels: whatever comes, no line is drawn over a gap or faster than the bike goes.
    func testNoLineIsEverAGuess() {
        var noise = MadeUp.Noise(), t = 0.0, east = 0.0, fixes: [GPSFix] = []
        for _ in 0..<5000 {
            let hole = noise.next() > 0.985 ? 40 * abs(noise.next()) : 0
            t += 1 + hole
            east += 8 * (1 + hole)
            fixes.append(MadeUp.fix(t, east + 4 * noise.next() + (noise.next() > 0.97 ? 700 * noise.next() : 0), 4 * noise.next(),
                                    accuracy: noise.next() > 0.9 ? 60 : 8))
        }
        let points = run(fixes)
        XCTAssertGreaterThan(points.count, 3000)
        for (a, b) in zip(points, points.dropFirst()) {
            XCTAssertLessThan(a.t, b.t)
            guard !b.brk else { continue }
            XCTAssertLessThanOrEqual(b.t - a.t, 11.01)
            XCTAssertLessThanOrEqual(a.spot.meters(to: b.spot), 31 * max(1, b.t - a.t) + 0.01)
        }
    }
}
