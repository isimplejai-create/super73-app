import XCTest

final class RideSamplesTests: XCTestCase {
    private let trip = UUID()

    func testCSVCountsTimeFromTheFirstReadingAndShowsGapsAsJumps() {
        let ride = RideSamples(tripID: trip, samples: [
            PowerSample(t: 500.25, mV: 53720, mA: 0),
            PowerSample(t: 501.45, mV: 49100, mA: -25700),
            PowerSample(t: 560.25, mV: 54000, mA: 2000),
        ])
        XCTAssertEqual(ride.csv(), """
            time_s,volts,battery_amps,watts
            0.0,53.720,0.000,0.0
            1.2,49.100,25.700,1261.9
            60.0,54.000,-2.000,-108.0
            """)
    }

    func testCSVOfNoReadingsIsJustTheHeader() {
        XCTAssertEqual(RideSamples(tripID: trip, samples: []).csv(), "time_s,volts,battery_amps,watts")
    }

    func testSurvivesSavingAndLoading() throws {
        let ride = RideSamples(tripID: trip, samples: [PowerSample(t: 1.5, mV: 50000, mA: -1234)])
        let back = try JSONDecoder().decode(RideSamples.self, from: JSONEncoder().encode(ride))
        XCTAssertEqual(back, ride)
    }
}
