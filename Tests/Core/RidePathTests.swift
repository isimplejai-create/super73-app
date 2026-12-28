import XCTest

/// A ride's path: its colours, its top speed, and the point for a time.
final class RidePathTests: XCTestCase {
    private func path(_ points: [PathPoint]) -> RidePath { RidePath(tripID: UUID(), points: points) }
    private func reading(_ t: Double, _ amps: Double) -> PowerSample { PowerSample(t: t, mV: 50000, mA: Int(-amps * 1000)) }

    func testFiveStepsAndGrey() {
        let steps: [(Double?, AmpBand)] = [(nil, .none), (-3, .under5), (0, .under5), (4.999, .under5), (5, .to15), (14.9, .to15),
                                           (15, .to25), (25, .to40), (40, .to40), (40.1, .over40), (55, .over40)]
        for (amps, band) in steps { XCTAssertEqual(AmpBand(amps), band, "\(amps ?? -1)") }
        XCTAssertEqual(AmpBand.allCases.map(\.words), ["no reading", "under 5 A", "5 to 15 A", "15 to 25 A", "25 to 40 A", "over 40 A"])
    }

    func testRunsShareTheirEndsAndBreakAtGaps() {
        let ride = path([MadeUp.point(0, 0, brk: true), MadeUp.point(1, 8), MadeUp.point(2, 16), MadeUp.point(3, 24),
                         MadeUp.point(60, 400, brk: true), MadeUp.point(61, 408)])
        let runs = ride.runs(samples: [reading(0.5, 3), reading(1.9, 30), reading(60.5, 30)])
        XCTAssertEqual(runs, [ColorRun(band: .under5, spots: [MadeUp.spot(0), MadeUp.spot(8)]),
                              ColorRun(band: .to40, spots: [MadeUp.spot(8), MadeUp.spot(16), MadeUp.spot(24)]),
                              ColorRun(band: .to40, spots: [MadeUp.spot(400), MadeUp.spot(408)])])
    }

    func testAReadingCountsFor3SecondsAndNeverBeforeItCame() {
        let ride = path([MadeUp.point(0, 0, brk: true), MadeUp.point(1, 8), MadeUp.point(5, 40), MadeUp.point(5.1, 44)])
        XCTAssertEqual(ride.runs(samples: [reading(2, 20)]).map(\.band), [.none, .to25, .none])
        XCTAssertEqual(ride.runs(samples: []).map(\.band), [.none])
    }

    func testAPointAloneAndAStandingBikeDrawNothing() {
        let ride = path([MadeUp.point(0, 0, brk: true), MadeUp.point(20, 90, brk: true), MadeUp.point(30, 90), MadeUp.point(40, 90),
                         MadeUp.point(41, 98)])
        XCTAssertEqual(ride.runs(samples: []), [ColorRun(band: .none, spots: [MadeUp.spot(90), MadeUp.spot(98)])])
        XCTAssertEqual(path([]).runs(samples: []), [])
    }

    func testTheLiveLineIsTheSameAsTheSavedOne() {
        var noise = MadeUp.Noise(), line = PathLine(), points: [PathPoint] = [], samples: [PowerSample] = []
        for i in 0..<2000 {
            let t = Double(i)
            samples.append(reading(t + 0.3, 30 * (1 + noise.next())))
            points.append(MadeUp.point(t + 0.9, 8 * t, brk: i == 0 || noise.next() > 0.98))
            line.add(points[i], amps: samples[i].amps)
        }
        XCTAssertEqual(line.runs, path(points).runs(samples: samples))
        XCTAssertGreaterThan(line.runs.count, 200)
        XCTAssertEqual(line.start, points[0].spot)
    }

    /// The app was closed during the ride: what is on disk comes a moment after the first new fixes.
    func testWhatWasKeptComesBeforeWhatIsNew() {
        let kept = path([MadeUp.point(0, 0, brk: true), MadeUp.point(1, 8)])
        var line = PathLine()
        line.add(MadeUp.point(500, 900, brk: true), amps: 10)
        line.add(MadeUp.point(501, 908), amps: 10)
        line.put(before: kept, samples: [reading(0.5, 2)])
        line.add(MadeUp.point(502, 916), amps: 10)
        XCTAssertEqual(line.runs, [ColorRun(band: .under5, spots: [MadeUp.spot(0), MadeUp.spot(8)]),
                                   ColorRun(band: .to15, spots: [MadeUp.spot(900), MadeUp.spot(908), MadeUp.spot(916)])])
        XCTAssertEqual(line.start, MadeUp.spot(0))
        var other = PathLine()
        other.put(before: kept, samples: [])
        other.add(MadeUp.point(502, 916, brk: true), amps: nil)
        XCTAssertEqual(other.runs.count, 1, "no line from the old end to the new start")
    }

    func testTopSpeedStartAndEnd() {
        let points = [MadeUp.point(0, 0, mps: 3, brk: true), MadeUp.point(1, 8, mps: 9), MadeUp.point(2, 16, mps: 9), MadeUp.point(3, 24, mps: nil)]
        XCTAssertEqual(path(points).topSpeed, points[1], "the first time it was that fast")
        XCTAssertNil(path([MadeUp.point(0, 0, mps: nil), MadeUp.point(1, 1, mps: 0)]).topSpeed)
        XCTAssertNil(path([]).topSpeed)
    }

    func testThePointForATime() {
        let p = [MadeUp.point(10, 0, brk: true), MadeUp.point(12, 16), MadeUp.point(60, 400, brk: true), MadeUp.point(70, 400)]
        let ride = path(p)
        XCTAssertEqual(ride.point(at: 10), p[0])
        XCTAssertEqual(ride.point(at: 10.9), p[0])
        XCTAssertEqual(ride.point(at: 11.1), p[1])
        XCTAssertEqual(ride.point(at: 13), p[1], "the amps come every 1.2 s, so the end of a line reaches a little further")
        XCTAssertNil(ride.point(at: 14), "in the gap")
        XCTAssertNil(ride.point(at: 58))
        XCTAssertEqual(ride.point(at: 64), p[2], "standing is no gap")
        XCTAssertEqual(ride.point(at: 67), p[3])
        XCTAssertNil(ride.point(at: 0))
        XCTAssertNil(ride.point(at: 100))
        XCTAssertNil(ride.point(at: .nan))
        XCTAssertNil(path([]).point(at: 1))
    }

    func testWordsForARideWithoutAPath() {
        // When this app was first started, and rides around that moment. A ride that began later should have a file: the disk was
        // full, or the rides came from a backup, which has no paths. The app cannot know which.
        let since = Date(timeIntervalSince1970: 1_780_000_000)
        XCTAssertEqual(RidePath.note(hasFile: false, path: nil, start: since - 60, since: since), "This ride is from before the app recorded paths.")
        XCTAssertEqual(RidePath.note(hasFile: false, path: nil, start: since + 60, since: since), "No path was saved for this ride.")
        XCTAssertEqual(RidePath.note(hasFile: false, path: nil, start: since - 60, since: nil), "No path was saved for this ride.")
        XCTAssertEqual(RidePath.note(hasFile: true, path: nil, start: since, since: since), "The path of this ride cannot be read.")
        XCTAssertEqual(RidePath.note(hasFile: true, path: path([]), start: since, since: since), "No path: location was off, or GPS found no good signal.")
        XCTAssertNil(RidePath.note(hasFile: true, path: path([MadeUp.point(0, 0)]), start: since, since: since))
    }

    func testFiveHoursAreQuick() {
        var points: [PathPoint] = [], samples: [PowerSample] = []
        for i in 0..<18000 {
            points.append(MadeUp.point(Double(i), 8 * Double(i), brk: i == 0))
            samples.append(reading(Double(i) + 0.5, Double(i % 50)))
        }
        let ride = path(points), began = Date()
        XCTAssertGreaterThan(ride.runs(samples: samples).count, 1000)
        for t in stride(from: 0.0, to: 18000, by: 10) { XCTAssertNotNil(ride.point(at: t)) }
        // A debug build on CI's old Mac takes 0.5 s. Work that grew with the square of the ride would take minutes.
        XCTAssertLessThan(Date().timeIntervalSince(began), 2)
    }
}
