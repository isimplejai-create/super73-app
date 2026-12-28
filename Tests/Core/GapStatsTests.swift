import XCTest

/// The numbers of the simulator's timing check.
final class GapStatsTests: XCTestCase {
    func testGapsBetweenSends() throws {
        // 100 gaps: 97 of 50 ms, and 100, 101 and 300 ms.
        let gaps = Array(repeating: 50.0, count: 97) + [100, 300, 101]
        let times = gaps.reduce(into: [1000.0]) { $0.append($0.last! + $1) }
        let stats = try XCTUnwrap(GapStats(sends: times))
        XCTAssertEqual(stats.sends, 101)
        XCTAssertEqual(stats.median, 50, accuracy: 1e-6)
        XCTAssertEqual(stats.p99, 101, accuracy: 1e-6, "99 of 100 are not longer")
        XCTAssertEqual(stats.worst, 300, accuracy: 1e-6)
        XCTAssertEqual(stats.over(100.5), 2)
        XCTAssertEqual(stats.over(250), 1)
    }

    func testAnEvenNumberOfGaps() throws {
        XCTAssertEqual(try XCTUnwrap(GapStats(sends: [0, 50, 110])).median, 55)
    }

    func testTimesThatSomebodyWaited() throws {
        let stats = try XCTUnwrap(GapStats(waits: [3, 1, 2]))
        XCTAssertEqual(stats.median, 2)
        XCTAssertEqual(stats.worst, 3)
        XCTAssertNil(GapStats(waits: []))
    }

    func testNothingMeasuredIsNoNumbers() {
        XCTAssertNil(GapStats(sends: []))
        XCTAssertNil(GapStats(sends: [5]))
    }
}
