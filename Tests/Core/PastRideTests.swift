import XCTest

/// A ride from the list: its chart, and what a finger on the chart shows on the map.
final class PastRideTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private func trip(_ seconds: Double) -> Trip { Trip(start: start, end: start.addingTimeInterval(seconds), meters: 900, maxSpeedMps: 12) }
    private func reading(_ t: Double, _ amps: Double) -> PowerSample { PowerSample(t: t, mV: 50_000, mA: Int(-amps * 1000)) }
    private func path(_ ride: Trip, _ points: [PathPoint]) -> RidePath { RidePath(tripID: ride.id, points: points) }

    /// 100 s with a tunnel from 40 to 60 s, and a reading each second.
    private func made() -> PastRide {
        let ride = trip(100)
        var points: [PathPoint] = []
        for i in 0...100 where i <= 40 || i >= 60 {
            points.append(MadeUp.point(Double(i), Double(i) * 8, mps: i == 77 ? 12 : 8, brk: i == 0 || i == 60))
        }
        return PastRide(ride, samples: (0...100).map { reading(Double($0), $0 < 50 ? 3 : 30) }, path: path(ride, points))
    }

    func testTheMarksOnTheMap() {
        let ride = made()
        XCTAssertEqual(ride.start, MadeUp.spot(0))
        XCTAssertEqual(ride.end, MadeUp.spot(800))
        XCTAssertEqual(ride.top, MadeUp.spot(77 * 8))
        XCTAssertEqual(ride.runs.map(\.band), [.under5, .to40])
        XCTAssertEqual(ride.seconds, 100)
    }

    func testAFingerOnTheChartIsAPlaceOnThePath() {
        let ride = made(), here = ride.moment(at: 20.2)
        XCTAssertEqual(here.spot, MadeUp.spot(160))
        XCTAssertEqual(here.reading?.amps, 3)
        XCTAssertEqual(here.mps, 8)
        let tunnel = ride.moment(at: 50)
        XCTAssertNil(tunnel.spot, "no dot in a gap")
        XCTAssertNil(tunnel.mps)
        XCTAssertEqual(tunnel.reading?.amps, 30, "the bike's readings went on")
        XCTAssertEqual(ride.moment(at: -5).t, 0)
        XCTAssertEqual(ride.moment(at: 500).t, 100)
    }

    func testWithoutReadingsTheDotStillMoves() {
        let ride = trip(60), past = PastRide(ride, samples: [], path: path(ride, (0...60).map { MadeUp.point(Double($0), Double($0) * 8) }))
        XCTAssertNil(past.moment(at: 30).reading)
        XCTAssertEqual(past.moment(at: 30).spot, MadeUp.spot(240))
        XCTAssertFalse(past.hasReadings)
    }

    func testARideWithoutAPath() {
        let ride = trip(60)
        for path in [nil, path(ride, [])] {
            let past = PastRide(ride, samples: [reading(1, 5)], path: path)
            XCTAssertNil(past.start)
            XCTAssertNil(past.end)
            XCTAssertNil(past.top)
            XCTAssertTrue(past.runs.isEmpty)
            XCTAssertNil(past.moment(at: 1).spot)
            XCTAssertTrue(past.hasReadings)
        }
    }

    func testWhatCameLongAfterTheLastRidingIsNotShown() {
        // The ride ended by itself: a day of standing, and a car, were recorded too.
        let ride = trip(600)
        let times: [Double] = (0...9000).map { Double($0) * 10 }
        let points: [PathPoint] = times.map { t in MadeUp.point(t, t * 8, mps: t > 50_000 ? 30 : 8) }
        let past = PastRide(ride, samples: times.map { t in reading(t, 1) }, path: path(ride, points), endedByItself: true)
        XCTAssertEqual(past.seconds, 600)
        XCTAssertEqual(past.top, MadeUp.spot(0), "the first with the ride's own top speed")
        XCTAssertEqual(past.end, MadeUp.spot(4800))
        XCTAssertEqual(past.samples.last?.t, 600)
    }

    func testTheWalkHomeAfterAForgottenRideIsNotPartOfIt() {
        let ride = trip(3600)
        let points: [PathPoint] = (0...5400).map { i in MadeUp.point(Double(i), Double(i), mps: 1) }
        let past = PastRide(ride, samples: [reading(3599, 2), reading(3601, 0)], path: path(ride, points), endedByItself: true)
        XCTAssertEqual(past.seconds, 3600)
        XCTAssertEqual(past.end, MadeUp.spot(3600))
        XCTAssertEqual(past.samples.count, 1)
    }

    /// Its file can still be longer than the ride: the clock on the wall was set back meanwhile. Nothing is left out.
    func testARideThatWasEndedByHandIsNeverCut() {
        for long in [700.0, 9000] {
            let ride = trip(600), past = PastRide(ride, samples: [reading(long, 1)], path: path(ride, [MadeUp.point(long, 50)]))
            XCTAssertEqual(past.seconds, long)
            XCTAssertTrue(past.hasPath)
        }
    }

    // MARK: The chart

    func testTheChartIsTheWholeRide() {
        let ride = made(), chart = RideChart(ride.samples, seconds: ride.seconds, width: 300)
        XCTAssertEqual(chart.x(at: 0), 0)
        XCTAssertEqual(chart.x(at: 100), 300)
        XCTAssertEqual(chart.time(atX: 150), 50)
        XCTAssertEqual(chart.time(atX: -20), 0)
        XCTAssertEqual(chart.time(atX: 900), 100)
        XCTAssertEqual(chart.bars.count, 150, "a reading each second leaves no hole")
        XCTAssertEqual(chart.peak?.amps, 30)
    }

    func testALongRideKeepsItsPeaksAndItsGaps() {
        // 5 hours. One reading of 49 A, and ten minutes without any.
        var samples: [PowerSample] = []
        for i in 0...15_000 {
            let t = Double(i) * 1.2
            if t < 6000 || t > 6600 { samples.append(reading(t, i == 7500 ? 49 : 10)) }
        }
        let chart = RideChart(samples, seconds: 18_000, width: 360)
        XCTAssertEqual(chart.bars.map(\.amps).max(), 49)
        XCTAssertEqual(chart.peak?.amps, 49)
        XCTAssertLessThanOrEqual(chart.bars.count, 180)
        XCTAssertTrue(chart.bars.allSatisfy { $0.x < chart.x(at: 5990) + 2 || $0.x > chart.x(at: 6610) - 4 }, "a gap is a gap")
        XCTAssertTrue(chart.bars.contains { $0.band == .over40 })
    }

    func testAShortSilenceOfABarIsFilledAndALongOneIsNot() {
        // Bars of half a second, readings each 2 s, then none for 10 s.
        let chart = RideChart([0.0, 2, 4, 14, 16].map { reading($0, 8) }, seconds: 20, width: 80)
        let times = chart.bars.map { chart.time(atX: $0.x) }
        XCTAssertTrue(times.contains { $0 > 2.4 && $0 < 3.6 })
        XCTAssertFalse(times.contains { $0 > 7.1 && $0 < 13.9 })
    }

    func testChargingAndNothing() {
        let chart = RideChart([reading(0, -2), reading(1, 0)], seconds: 2, width: 10)
        XCTAssertTrue(chart.bars.allSatisfy { $0.amps == 0 && $0.band == .under5 })
        XCTAssertTrue(RideChart([], seconds: 60, width: 300).bars.isEmpty)
        XCTAssertNil(RideChart([], seconds: 60, width: 300).peak)
        XCTAssertTrue(RideChart([reading(0, 5)], seconds: 0, width: 0).bars.isEmpty)
        XCTAssertEqual(RideChart([reading(0, 5)], seconds: 0, width: 300).time(atX: 50), 0)
    }

    func testItIsQuick() {
        let samples = (0..<20_000).map { reading(Double($0) * 1.2, Double($0 % 50)) }
        let begin = Date()
        for _ in 0..<20 { _ = RideChart(samples, seconds: 24_000, width: 366) }
        XCTAssertLessThan(Date().timeIntervalSince(begin), 3)
    }

    func testTimeInWords() {
        for (t, text) in [(0.0, "0:00"), (64.4, "1:04"), (599.9, "9:59"), (3600, "1:00:00"), (12_345, "3:25:45")] { XCTAssertEqual(rideTime(t), text) }
    }

    // MARK: The page

    func testItsNumbersFitInARow() {
        for width in [375.0, 402, 440] {
            for scale in [1.0, TextFit.mostPlaced] {
                let cells = [["Distance, GPS", "188.88 mi"], ["Time", "10 h 59 min"], ["Top speed", "38 mph"], ["Battery", "100 to 12 %"]]
                let used = cells.map { FontWidths.width($0[0], PastRide.captionSize * scale).maxed(FontWidths.width($0[1], PastRide.valueSize * scale, "Medium")) }
                XCTAssertLessThanOrEqual(used.reduce(0, +) + 3 * 8, width - 2 * ScreenGrid.margin, "\(width) at \(scale)")
            }
        }
    }
}

private extension Double { func maxed(_ o: Double) -> Double { Swift.max(self, o) } }
