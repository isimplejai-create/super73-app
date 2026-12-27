import XCTest

/// The list of rides on disk: a full disk, a damaged list and one that cannot be read yet lose no ride.
final class TripFileTests: XCTestCase {
    private var folder: URL!
    private var url: URL { folder.appendingPathComponent("trips.json") }
    private var aside: [String] {
        try! FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0 != "trips.json" }.sorted()
    }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("trips-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func ride(_ start: Double, ended: Bool = true) -> Trip {
        let begin = Date(timeIntervalSinceReferenceDate: start)
        return Trip(start: begin, end: ended ? begin + 600 : nil, meters: 1200)
    }

    private func bytes(_ name: String = "trips.json") -> String {
        (try? Data(contentsOf: folder.appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) } ?? "none"
    }

    // MARK: The file

    func testWritesTheListAsBuild8Does() throws {
        var file = TripFile(folder: folder)
        XCTAssertEqual(file.load(), [])
        XCTAssertFalse(file.isWhole, "no list says nothing about readings that are there")
        let rides = [ride(2000), ride(1000)]
        XCTAssertEqual(file.save(rides), rides)
        XCTAssertEqual(try JSONDecoder().decode([Trip].self, from: Data(contentsOf: url)), rides)
        var next = TripFile(folder: folder)
        XCTAssertEqual(next.load(), rides)
        XCTAssertTrue(next.isWhole)
        XCTAssertEqual(aside, [])
    }

    func testADamagedListIsCopiedAsideOnceBeforeItIsReplaced() throws {
        try Data("[{\"id\":".utf8).write(to: url)
        var file = TripFile(folder: folder)
        XCTAssertEqual(file.load(), [])
        XCTAssertFalse(file.isWhole)
        // The app is opened again, without a ride in between.
        file = TripFile(folder: folder)
        XCTAssertEqual(file.load(), [])
        XCTAssertEqual(aside, ["trips-unreadable-1.json"], "one copy of one damaged list")
        XCTAssertEqual(bytes("trips-unreadable-1.json"), "[{\"id\":")
        XCTAssertNotNil(file.save([ride(1)]))
        XCTAssertEqual(bytes("trips-unreadable-1.json"), "[{\"id\":")
        // Now the list is good, but the readings of the rides in the copy are still nobody else's.
        file = TripFile(folder: folder)
        XCTAssertEqual(file.load().count, 1)
        XCTAssertFalse(file.isWhole)
    }

    func testAnotherDamagedListGetsAnotherName() throws {
        for (i, text) in ["first", "second", "first"].enumerated() {
            try Data(text.utf8).write(to: url)
            var file = TripFile(folder: folder)
            XCTAssertEqual(file.load(), [], "\(i)")
        }
        XCTAssertEqual(aside.map(bytes), ["first", "second"])
    }

    func testNothingReplacesADamagedListThatCouldNotBeCopied() throws {
        try Data("broken".utf8).write(to: url)
        var file = TripFile(folder: folder, write: { _, _ in false })
        XCTAssertEqual(file.load(), [])
        XCTAssertNil(file.save([ride(1)]))
        XCTAssertEqual(bytes(), "broken")
        XCTAssertEqual(aside, [])
    }

    /// Before the first unlock after a restart, a file is there and cannot be read.
    func testAListThatCouldNotBeReadYetIsReadBeforeItIsReplaced() throws {
        let old = [ride(2000), ride(1000)], new = ride(3000)
        // A folder in its place is there, and cannot be read as a file.
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var file = TripFile(folder: folder)
        XCTAssertEqual(file.load(), [])
        XCTAssertFalse(file.isWhole)
        XCTAssertNil(file.save([new]))
        try FileManager.default.removeItem(at: url)
        try JSONEncoder().encode(old).write(to: url)
        XCTAssertEqual(file.save([new, old[0]]), [new] + old, "every ride once")
        XCTAssertEqual(file.save([new]), [new], "from then on the list in hand is the list")
        XCTAssertEqual(aside, [])
    }

    func testAFullDiskSaysSo() {
        var isFull = true
        var file = TripFile(folder: folder, write: { data, to in !isFull && (try? data.write(to: to)) != nil })
        _ = file.load()
        XCTAssertNil(file.save([ride(1)]))
        isFull = false
        XCTAssertNotNil(file.save([ride(1)]))
    }

    // MARK: Rides that are not on disk yet

    func testARideThatEndedIsKeptUntilTheListIsSaved() {
        let ended = ride(1000)
        var unsaved = UnsavedRides()
        XCTAssertNil(unsaved.kept(running: nil).current)
        unsaved.add(ended)
        unsaved.tried(isSaved: false, now: 50)
        XCTAssertEqual(unsaved.kept(running: nil).current, ended)
        XCTAssertEqual(unsaved.kept(running: nil).others, [])
        unsaved.tried(isSaved: true, now: 60)
        XCTAssertNil(unsaved.kept(running: nil).current)
        XCTAssertFalse(unsaved.isDue(at: 1000))
    }

    func testANewRideTakesThePlaceAndTheOthersStay() {
        let first = ride(1000), second = ride(2000), running = ride(3000, ended: false)
        var unsaved = UnsavedRides()
        for r in [first, second] {
            unsaved.add(r)
            unsaved.tried(isSaved: false, now: 0)
        }
        XCTAssertEqual(unsaved.kept(running: running).current, running)
        XCTAssertEqual(unsaved.kept(running: running).others, [second, first])
        XCTAssertEqual(unsaved.kept(running: nil).current, second)
        XCTAssertEqual(unsaved.kept(running: nil).others, [first])
        unsaved.forget([second.id])
        XCTAssertEqual(unsaved.rides, [first], "a deleted ride does not come back")
    }

    func testTriesAgainEvery10Seconds() {
        var unsaved = UnsavedRides()
        XCTAssertFalse(unsaved.isDue(at: 0))
        unsaved.add(ride(1))
        XCTAssertTrue(unsaved.isDue(at: 0), "nobody has tried yet")
        unsaved.tried(isSaved: false, now: 100)
        XCTAssertFalse(unsaved.isDue(at: 109.9))
        XCTAssertTrue(unsaved.isDue(at: 110))
        XCTAssertTrue(unsaved.isDue(at: 20), "a clock that began again")
        // The rest of the list can be behind as well, after a deletion.
        unsaved.forget(unsaved.rides.map(\.id))
        XCTAssertTrue(unsaved.isDue(at: 110))
        unsaved.tried(isSaved: true, now: 110)
        XCTAssertFalse(unsaved.isDue(at: 200))
    }

    // MARK: The next start of the app

    func testARunningRideGoesOn() {
        let saved = [ride(1000)], running = ride(2000, ended: false)
        let start = RidesAtStart(saved: saved, current: running, others: [])
        XCTAssertEqual(start.running, running)
        XCTAssertEqual(start.trips, saved)
        XCTAssertEqual(start.unsaved, [])
    }

    func testARideThatEndedOnAFullDiskIsInTheListAndDoesNotRunOn() {
        let saved = [ride(1000)], ended = ride(3000), older = ride(2000)
        var start = RidesAtStart(saved: saved, current: ended, others: [older])
        XCTAssertNil(start.running)
        XCTAssertEqual(start.trips, [ended, older] + saved)
        XCTAssertEqual(start.unsaved, [ended, older])
        // The app was closed with another ride running.
        let running = ride(4000, ended: false)
        start = RidesAtStart(saved: saved, current: running, others: [ended])
        XCTAssertEqual(start.running, running)
        XCTAssertEqual(start.trips, [ended] + saved)
    }

    /// Closed between saving the list and forgetting the ride.
    func testARideThatIsInTheListAlreadyIsThereOnce() {
        let ended = ride(3000)
        for current in [ended, { var t = ended; t.end = nil; return t }()] {
            let start = RidesAtStart(saved: [ended], current: current, others: [ended])
            XCTAssertNil(start.running)
            XCTAssertEqual(start.trips, [ended])
            XCTAssertEqual(start.unsaved, [])
        }
    }
}
