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

    /// UserDefaults, for an app that can be closed after any of its writes.
    private final class Kept {
        var values: [String: Data] = [:]
        var writesLeft = Int.max

        func write(_ unsaved: UnsavedRides, running: Trip?) {
            unsaved.write(running: running) { key, value in
                guard self.writesLeft > 0 else { return }
                self.writesLeft -= 1
                self.values[key] = value
            }
        }

        func start(saved: [Trip] = []) -> RidesAtStart { RidesAtStart(saved: saved) { self.values[$0] } }
    }

    func testARideThatEndedIsKeptUntilTheListIsSaved() {
        let ended = ride(1000), kept = Kept()
        var unsaved = UnsavedRides()
        unsaved.add(ended)
        XCTAssertEqual(unsaved.tried(isSaved: false, now: 50), [])
        kept.write(unsaved, running: nil)
        XCTAssertEqual(try? JSONDecoder().decode(Trip.self, from: kept.values["trip.current"] ?? Data()), ended, "build 8 finds it")
        XCTAssertEqual(kept.start().trips, [ended])
        XCTAssertEqual(unsaved.tried(isSaved: true, now: 60), [])
        kept.write(unsaved, running: nil)
        XCTAssertEqual(kept.values, [:])
        XCTAssertFalse(unsaved.isDue(at: 1000))
    }

    /// Whatever ride takes the one place of `trip.current`, and wherever the app is closed: nothing is lost or doubled.
    func testAClosedAppLosesNoRideBetweenTwoWrites() {
        let a = ride(1000), b = ride(2000), running = ride(3000, ended: false)
        for writes in 0...2 {
            // A waits, B starts.
            let kept = Kept()
            var unsaved = UnsavedRides()
            unsaved.add(a)
            kept.write(unsaved, running: nil)
            kept.writesLeft = writes
            kept.write(unsaved, running: running)
            XCTAssertEqual(kept.start().trips, [a], "closed after \(writes) writes")
            XCTAssertEqual(kept.start().unsaved, [a])
            XCTAssertEqual(kept.start().running, writes == 2 ? running : nil)

            // B has ended too, and is deleted while A still waits.
            unsaved.add(b)
            kept.writesLeft = .max
            kept.write(unsaved, running: nil)
            XCTAssertEqual(kept.start().trips, [b, a])
            unsaved.forget([b.id])
            kept.writesLeft = writes
            kept.write(unsaved, running: nil)
            XCTAssertEqual(kept.start().trips.filter { $0.id == a.id }, [a], "closed after \(writes) writes")
        }
    }

    func testReadingsOfADeletedRideGoWhenTheListIsSaved() {
        let one = UUID(), other = UUID()
        var unsaved = UnsavedRides()
        unsaved.forget([one])
        XCTAssertEqual(unsaved.tried(isSaved: false, now: 0), [], "the list on disk still has it")
        unsaved.forget([other])
        XCTAssertEqual(unsaved.tried(isSaved: false, now: 5), [])
        XCTAssertTrue(unsaved.isDue(at: 15))
        XCTAssertEqual(unsaved.tried(isSaved: true, now: 15), [one, other])
        XCTAssertEqual(unsaved.tried(isSaved: true, now: 20), [], "once")
    }

    func testTriesAgainEvery10Seconds() {
        var unsaved = UnsavedRides()
        XCTAssertFalse(unsaved.isDue(at: 0))
        unsaved.add(ride(1))
        XCTAssertTrue(unsaved.isDue(at: 0), "nobody has tried yet")
        _ = unsaved.tried(isSaved: false, now: 100)
        XCTAssertFalse(unsaved.isDue(at: 109.9))
        XCTAssertTrue(unsaved.isDue(at: 110))
        XCTAssertTrue(unsaved.isDue(at: 20), "a clock that began again")
        // The rest of the list can be behind as well, after a deletion.
        unsaved.forget(unsaved.rides.map(\.id))
        XCTAssertTrue(unsaved.isDue(at: 110))
        _ = unsaved.tried(isSaved: true, now: 110)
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

    func testNoRideIsThereTwice() {
        let a = ride(1000), b = ride(2000), c = ride(3000, ended: false)
        var start = RidesAtStart(saved: [a, a], current: b, others: [b, a, b])
        XCTAssertEqual(start.trips, [b, a])
        XCTAssertEqual(start.unsaved, [b])
        start = RidesAtStart(saved: [], current: c, others: [{ var t = c; t.end = t.start + 60; return t }(), b])
        XCTAssertNil(start.running, "it has ended")
        XCTAssertEqual(start.trips.map(\.id), [c.id, b.id])
    }
}
