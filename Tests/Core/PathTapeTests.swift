import XCTest

/// The path of a ride on disk, beside its battery readings.
final class PathTapeTests: XCTestCase {
    private let trip = Trip(start: Date(timeIntervalSinceReferenceDate: 700_000_000))
    private var folder: URL!
    private var power: URL { folder.appendingPathComponent("power") }
    private var paths: URL { folder.appendingPathComponent("path") }

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("path-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func reels() -> RideReels { RideReels(folder: folder) }
    private func reading(_ t: Double) -> PowerSample { PowerSample(t: t, mV: 50000, mA: -9000) }
    private func file(_ id: UUID) -> URL { paths.appendingPathComponent(id.uuidString + ".json") }

    func testAPathComesBackAsItWas() throws {
        var tape = PathTape(trip: trip.id, start: trip.start, wall: trip.start, clock: 500, kept: nil)
        XCTAssertTrue(tape.add(MadeUp.point(501, 0, brk: true)))
        XCTAssertTrue(tape.add(MadeUp.point(502.25, 8, mps: nil)))
        XCTAssertFalse(tape.add(MadeUp.point(502.25, 16)))
        let path = try XCTUnwrap(RidePath.read(tape.file, of: trip.id))
        XCTAssertEqual(path.points.map(\.t), [1, 2.25], "seconds since the ride began, as in the power file")
        XCTAssertEqual(path.points.map(\.brk), [true, false])
        XCTAssertEqual(path.points.map(\.mps), [8, nil])
        XCTAssertLessThan(path.points[1].spot.meters(to: MadeUp.spot(8)), 0.1)
    }

    func testFiveHoursAreSmallAndQuick() throws {
        var tape = PathTape(trip: trip.id, start: trip.start, wall: trip.start, clock: 0, kept: nil)
        for i in 0..<18000 { XCTAssertTrue(tape.add(MadeUp.point(Double(i) + 0.123, 8.3 * Double(i), 3.7 * Double(i), mps: 8.123456))) }
        let began = Date()
        let file = tape.file
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.1)
        XCTAssertLessThan(file.count, 1_300_000)
        XCTAssertEqual(try XCTUnwrap(RidePath.read(file, of: trip.id)).points.count, 18000)
    }

    func testDamagedFilesAreNoPath() throws {
        let good = String(decoding: try JSONEncoder().encode(RidePath(tripID: trip.id, points: [MadeUp.point(1, 0), MadeUp.point(2, 8)])), as: UTF8.self)
        XCTAssertNotNil(RidePath.read(Data(good.utf8), of: trip.id))
        XCTAssertNil(RidePath.read(Data(good.utf8), of: UUID()), "another ride's")
        for bad in ["", "{", "[]", String(good.dropLast(9)), "{\"tripID\":\"\(trip.id.uuidString)\",\"points\":[{\"t\":1,\"lat\":95,\"lon\":0}]}",
                    "{\"tripID\":\"\(trip.id.uuidString)\",\"points\":[{\"t\":2,\"lat\":5,\"lon\":0},{\"t\":1,\"lat\":5,\"lon\":0}]}"] {
            XCTAssertNil(RidePath.read(Data(bad.utf8), of: trip.id), bad)
        }
    }

    // MARK: Both files of a ride

    func testBothAreWrittenEvery30Seconds() {
        var reels = reels()
        reels.begin(trip, wall: trip.start, clock: 0)
        for i in 0...29 {
            reels.add(MadeUp.point(Double(i), 8 * Double(i)))
            reels.add(reading(Double(i) + 0.5))
        }
        XCTAssertNil(reels.path.shelf.load(trip.id))
        XCTAssertNil(reels.power.shelf.load(trip.id))
        reels.add(MadeUp.point(30, 240))
        XCTAssertEqual(reels.path.shelf.load(trip.id)?.points.count, 31)
        XCTAssertNil(reels.power.shelf.load(trip.id), "each keeps its own time")
        reels.add(reading(30.5))
        XCTAssertEqual(reels.power.shelf.load(trip.id)?.samples.count, 31)
    }

    func testARideGoesOnAfterTheAppWasClosed() throws {
        var reels = reels()
        reels.begin(trip, wall: trip.start, clock: 100)
        for i in 0...30 { reels.add(MadeUp.point(100 + Double(i), 8 * Double(i), brk: i == 0)) }
        // Closed without a word. A new app starts two minutes into the ride, and its filter begins anew.
        reels = self.reels()
        let kept = reels.begin(trip, wall: trip.start + 120, clock: 1)
        XCTAssertEqual(kept.path?.points.count, 31)
        reels.add(MadeUp.point(3, 900, brk: true))
        reels.end()
        let points = try XCTUnwrap(reels.path.shelf.load(trip.id)).points
        XCTAssertEqual(points.last?.t, 122)
        XCTAssertEqual(points.last?.brk, true)
        XCTAssertEqual(points.count, 32)
    }

    /// Whichever file reaches further: afterwards one second is the same second in both.
    func testBothFilesHaveTheSameTimeAlsoAfterTheClockWasSetBack() throws {
        for (powerEnds, pathEnds) in [(60.0, 600.0), (600, 60)] {
            try? FileManager.default.removeItem(at: folder)
            var reels = reels()
            reels.begin(trip, wall: trip.start, clock: 0)
            reels.add(reading(powerEnds))
            reels.add(MadeUp.point(pathEnds, 0))
            reels.save()
            reels = self.reels()
            reels.begin(trip, wall: trip.start - 3600, clock: 0)
            reels.add(reading(5))
            reels.add(MadeUp.point(5, 8))
            reels.save()
            let t = try (XCTUnwrap(reels.power.shelf.load(trip.id)?.samples.last?.t), XCTUnwrap(reels.path.shelf.load(trip.id)?.points.last?.t))
            XCTAssertEqual(t.0, t.1)
            XCTAssertGreaterThan(t.0, 600)
        }
    }

    func testARideWithoutLocationHasAnEmptyFileAndNoAmpsFile() {
        var reels = reels()
        reels.begin(trip, wall: trip.start, clock: 0)
        reels.end()
        XCTAssertEqual(reels.path.shelf.load(trip.id)?.points, [], "so it is not taken for a ride from before")
        XCTAssertEqual(reels.path.shelf.rides, [trip.id])
        XCTAssertEqual(reels.power.shelf.rides, [], "no readings is no file, as before")
    }

    func testNothingIsKeptWithoutARide() {
        var reels = reels()
        reels.add(MadeUp.point(1, 0))
        reels.add(reading(1))
        reels.save()
        XCTAssertEqual(reels.path.shelf.rides, [])
        reels.begin(trip, wall: trip.start, clock: 0)
        reels.end()
        reels.add(MadeUp.point(2, 0))
        reels.save()
        XCTAssertEqual(reels.path.shelf.load(trip.id)?.points, [])
    }

    func testDeletingARideDeletesBoth() {
        let other = Trip(start: trip.start + 9000)
        var reels = reels()
        for ride in [trip, other] {
            reels.begin(ride, wall: ride.start, clock: 0)
            reels.add(MadeUp.point(1, 0))
            reels.add(reading(1))
            reels.end()
        }
        reels.delete([trip.id])
        XCTAssertEqual(reels.path.shelf.rides, [other.id])
        XCTAssertEqual(reels.power.shelf.rides, [other.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file(trip.id).path))
        // What a crash between the list and the files left.
        reels.look(known: [])
        XCTAssertEqual(reels.path.shelf.rides, [])
        XCTAssertEqual(reels.power.shelf.rides, [])
    }

    /// Undo and the late deletion are the ride list's. Nothing on disk changes before they are over.
    func testUndoKeepsThePath() {
        var reels = reels(), bin = RideBin(), unsaved = UnsavedRides()
        reels.begin(trip, wall: trip.start, clock: 0)
        reels.add(MadeUp.point(1, 0))
        reels.end()
        bin.put(trip.id, now: 0)
        bin.undo()
        XCTAssertEqual(bin.empty(), [])
        bin.put(trip.id, now: 10)
        XCTAssertFalse(bin.isOver(at: 14.9))
        XCTAssertTrue(bin.isOver(at: 15))
        unsaved.forget(bin.empty())
        reels.delete(unsaved.tried(isSaved: false, now: 15))
        XCTAssertEqual(reels.path.shelf.rides, [trip.id], "the list on disk still has the ride")
        reels.delete(unsaved.tried(isSaved: true, now: 25))
        XCTAssertEqual(reels.path.shelf.rides, [])
    }

    func testAFullDiskTriesAgainAndADeletedRideDoesNotComeBack() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: paths)   // a file where the folder should be
        let other = Trip(start: trip.start + 9000)
        var reels = reels()
        for ride in [trip, other] {
            reels.begin(ride, wall: ride.start, clock: 0)
            reels.add(MadeUp.point(1, 0))
            reels.end()
        }
        reels.delete([other.id])
        try FileManager.default.removeItem(at: paths)
        XCTAssertTrue(reels.save(), "the list of rides with a path has to be told anew")
        XCTAssertEqual(reels.path.shelf.rides, [trip.id])
    }

    // MARK: Backups

    /// A finished file is swapped in each time, and with it goes the mark that keeps it out of the backup.
    func testThePathIsMarkedAfterEveryWriteAndThePowerNever() {
        var marked: [String] = []
        var reels = RideReels(folder: folder, keepOut: { marked.append($0.lastPathComponent) })
        reels.begin(trip, wall: trip.start, clock: 0)
        reels.add(reading(1))
        reels.add(MadeUp.point(1, 0))
        XCTAssertEqual(marked, [])
        reels.save()
        XCTAssertEqual(marked, ["path", trip.id.uuidString + ".json"], "the folder first, so no file is ever in an open one")
        reels.add(MadeUp.point(2, 8))
        reels.save()
        XCTAssertEqual(marked.count, 4)
    }

    #if canImport(Darwin)
    func testThePhoneSaysThatItIsKeptOutOfTheBackup() throws {
        var reels = reels()
        reels.begin(trip, wall: trip.start, clock: 0)
        for i in 1...3 {
            reels.add(MadeUp.point(Double(i), 8 * Double(i)))
            reels.save()
            for url in [paths, file(trip.id)] {
                XCTAssertEqual(try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
            }
        }
    }
    #endif
}
