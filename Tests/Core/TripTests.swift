import XCTest

/// Saved rides keep build 8's format, and what is said about them.
final class TripTests: XCTestCase {
    /// As build 8 writes it: dates are seconds since 2001, what is not known is left out.
    private let saved = """
        [{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","start":788890000.5,"end":788890768.25,"meters":1207.5,\
        "maxSpeedMps":13.5,"socStart":99,"socEnd":96,"secondsByAssist":[0,4,700,10,0]},\
        {"id":"7F9619FF-8B86-D011-B42D-00CF4FC964FF","start":788800000,"meters":0,"maxSpeedMps":0,"secondsByAssist":[0,0,0,0,0]}]
        """

    func testReadsRidesOfBuild8() throws {
        let trips = try JSONDecoder().decode([Trip].self, from: Data(saved.utf8))
        XCTAssertEqual(trips.count, 2)
        XCTAssertEqual(trips[0].start.timeIntervalSinceReferenceDate, 788890000.5)
        XCTAssertEqual(trips[0].duration, 767.75)
        XCTAssertEqual(trips[0].batteryUsed, 3)
        XCTAssertEqual(trips[0].mainAssist, 2)
        XCTAssertNil(trips[1].end)
        XCTAssertNil(trips[1].batteryUsed)
        XCTAssertNil(trips[1].mainAssist)
    }

    func testWritesNothingThatBuild8DoesNotKnow() throws {
        let trips = try JSONDecoder().decode([Trip].self, from: Data(saved.utf8))
        let back = try JSONSerialization.jsonObject(with: JSONEncoder().encode(trips)) as? [[String: Any]]
        XCTAssertEqual(back.map { Set($0[0].keys) },
                       ["id", "start", "end", "meters", "maxSpeedMps", "socStart", "socEnd", "secondsByAssist"])
        XCTAssertEqual(back?[0]["start"] as? Double, 788890000.5)
        XCTAssertEqual(back.map { Set($0[1].keys) }, ["id", "start", "meters", "maxSpeedMps", "secondsByAssist"])
    }

    // MARK: Words

    func testDuration() {
        XCTAssertEqual(durationText(59), "0 min")
        XCTAssertEqual(durationText(767), "12 min")
        XCTAssertEqual(durationText(3 * 3600 + 5 * 60), "3 h 5 min")
    }

    func testBatteryFromAndTo() {
        var trip = Trip(start: Date())
        XCTAssertNil(trip.batteryText)
        trip.socStart = 99
        XCTAssertNil(trip.batteryText, "half of it says nothing")
        trip.socEnd = 96
        XCTAssertEqual(trip.batteryText, "99 to 96 %")
    }

    func testFileNameIsPlainLettersDigitsAndHyphens() {
        let trip = Trip(start: Date(timeIntervalSince1970: 1_766_765_520))   // 2025-12-26 16:12 UTC
        let name = trip.csvName(in: TimeZone(secondsFromGMT: 19800)!)
        XCTAssertEqual(name, "RX-ride-2025-12-26-2142.csv")
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        XCTAssertNil(name.dropLast(4).unicodeScalars.first { !plain.contains($0) })
    }
}
