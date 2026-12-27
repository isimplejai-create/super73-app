import XCTest

/// The battery readings of a ride while it is recorded, on disk, and after the app or the phone was started again.
final class RideTapeTests: XCTestCase {
    private let trip = UUID()
    private let start = Date(timeIntervalSinceReferenceDate: 788_890_000)
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tape-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func reading(_ t: Double, _ mA: Int = -20000) -> PowerSample { PowerSample(t: t, mV: 50000, mA: mA) }

    private func read(_ tape: RideTape) throws -> RideSamples {
        try XCTUnwrap(RideSamples.read(tape.file, of: trip))
    }

    // MARK: Time

    func testTimeCountsFromTheStartOfTheRide() throws {
        // The app has been open for 500 s when the ride starts.
        var tape = RideTape(trip: trip, start: start, wall: start, clock: 500, kept: nil)
        XCTAssertTrue(tape.add(reading(501.2)))
        XCTAssertTrue(tape.add(reading(502.4)))
        XCTAssertEqual(try read(tape).samples.map(\.t), [1.2, 2.4])
    }

    func testRideGoesOnAfterTheAppWasClosed() throws {
        let kept = RideSamples(tripID: trip, samples: [reading(1.2), reading(60)])
        // A minute and a half into the ride a new app starts, whose clock begins at nothing.
        var tape = RideTape(trip: trip, start: start, wall: start + 90, clock: 0.5, kept: kept)
        XCTAssertTrue(tape.add(reading(2.5)))
        XCTAssertEqual(try read(tape).samples.map(\.t), [1.2, 60, 92])
    }

    func testAWallClockThatWasSetBackLeavesAGapAndNeverGoesBack() throws {
        let kept = RideSamples(tripID: trip, samples: [reading(600)])
        var tape = RideTape(trip: trip, start: start, wall: start - 3600, clock: 10, kept: kept)
        XCTAssertTrue(tape.add(reading(10)))
        XCTAssertTrue(tape.add(reading(11)))
        let t = try read(tape).samples.map(\.t)
        XCTAssertEqual(t, [600, 603, 604], "how long it was is not known, only that the line must break")
        XCTAssertGreaterThanOrEqual(t[1] - t[0], PowerLog.gap)
    }

    func testAStartInTheFutureCountsFromNothing() throws {
        var tape = RideTape(trip: trip, start: start, wall: start - 50, clock: 10, kept: nil)
        XCTAssertTrue(tape.add(reading(12)))
        XCTAssertEqual(try read(tape).samples.map(\.t), [2])
    }

    func testAReadingThatIsNotLaterIsLeftOut() throws {
        var tape = RideTape(trip: trip, start: start, wall: start, clock: 0, kept: nil)
        XCTAssertTrue(tape.add(reading(5)))
        XCTAssertFalse(tape.add(reading(5)))
        XCTAssertFalse(tape.add(reading(5.0001)), "the same time once it is written down")
        XCTAssertFalse(tape.add(reading(3)))
        XCTAssertFalse(tape.add(reading(.nan)))
        XCTAssertEqual(try read(tape).samples.map(\.t), [5])
    }

    // MARK: When to write

    func testWritesEvery30SecondsAndOnlyWhatIsNew() {
        var tape = RideTape(trip: trip, start: start, wall: start, clock: 0, kept: nil)
        XCTAssertFalse(tape.isDue)
        XCTAssertFalse(tape.hasNews, "nothing was heard, so there is nothing to keep")
        for i in 0...24 { _ = tape.add(reading(100 + 1.2 * Double(i))) }
        XCTAssertFalse(tape.isDue, "28.8 s")
        XCTAssertTrue(tape.hasNews)
        _ = tape.add(reading(130))
        XCTAssertTrue(tape.isDue)
        tape.wasSaved()
        XCTAssertFalse(tape.isDue)
        XCTAssertFalse(tape.hasNews)
        _ = tape.add(reading(131.2))
        XCTAssertFalse(tape.isDue, "counts again from the first new one")
    }

    func testAFileFromBeforeIsNotNews() {
        let tape = RideTape(trip: trip, start: start, wall: start + 9, clock: 0,
                            kept: RideSamples(tripID: trip, samples: [reading(1)]))
        XCTAssertFalse(tape.hasNews)
    }

    func testSixHoursAreWrittenInAMoment() throws {
        var tape = RideTape(trip: trip, start: start, wall: start, clock: 0, kept: nil)
        let count = 6 * 3600 * 10 / 12
        for i in 0..<count { XCTAssertTrue(tape.add(reading(1.2 * Double(i), -(i % 52000)))) }
        let began = Date()
        let file = tape.file
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.1, "the file is put together while the ride goes on")
        XCTAssertLessThan(file.count, 1_000_000)
        let ride = try read(tape)
        XCTAssertEqual(ride.samples.count, count)
        XCTAssertEqual(ride.samples.last, PowerSample(t: (1.2 * Double(count - 1) * 1000).rounded() / 1000, mV: 50000, mA: -(count - 1)))
    }

    func testFileIsWhatRideSamplesWouldWrite() throws {
        var tape = RideTape(trip: trip, start: start, wall: start, clock: 0, kept: nil)
        XCTAssertEqual(try read(tape), RideSamples(tripID: trip, samples: []))
        _ = tape.add(reading(1.5, 700))
        XCTAssertEqual(try JSONDecoder().decode(RideSamples.self, from: tape.file),
                       RideSamples(tripID: trip, samples: [reading(1.5, 700)]))
    }

    // MARK: On disk

    func testKeepsAndDeletesOneFilePerRide() {
        let shelf = PowerShelf(folder: folder), other = UUID()
        XCTAssertEqual(shelf.rides, [])
        XCTAssertNil(shelf.load(trip), "no file is no amps")
        let ride = RideSamples(tripID: trip, samples: [reading(1)])
        XCTAssertTrue(shelf.save(try! JSONEncoder().encode(ride), of: trip))
        XCTAssertTrue(shelf.save(Data("{".utf8), of: other))
        XCTAssertEqual(shelf.rides, [trip, other])
        XCTAssertEqual(shelf.load(trip), ride)
        shelf.delete(trip)
        XCTAssertNil(shelf.load(trip))
        shelf.delete(trip)
        XCTAssertEqual(shelf.rides, [other])
    }

    func testDamagedFileIsNoAmps() throws {
        let shelf = PowerShelf(folder: folder)
        let good = String(decoding: try JSONEncoder().encode(RideSamples(tripID: trip, samples: [reading(1), reading(2)])), as: UTF8.self)
        let foreign = String(decoding: try JSONEncoder().encode(RideSamples(tripID: UUID(), samples: [reading(1)])), as: UTF8.self)
        let mixed = String(decoding: try JSONEncoder().encode(RideSamples(tripID: trip, samples: [reading(2), reading(1)])), as: UTF8.self)
        for bad in ["", "{", "[]", "null", String(good.dropLast(20)), foreign, mixed] {
            XCTAssertTrue(shelf.save(Data(bad.utf8), of: trip))
            XCTAssertNil(shelf.load(trip), bad)
        }
    }

    func testLeftoverFilesAreOnlyThoseOfRidesThatAreGone() {
        let shelf = PowerShelf(folder: folder), gone = UUID()
        for id in [trip, gone] { XCTAssertTrue(shelf.save(Data("{}".utf8), of: id)) }
        shelf.deleteAll(except: [trip])
        XCTAssertEqual(shelf.rides, [trip])
    }

    func testAFolderThatCannotBeWrittenIsNoCrash() {
        let shelf = PowerShelf(folder: URL(fileURLWithPath: "/dev/null/power"))
        XCTAssertFalse(shelf.save(Data("{}".utf8), of: trip))
        XCTAssertEqual(shelf.rides, [])
        shelf.delete(trip)
    }
}
