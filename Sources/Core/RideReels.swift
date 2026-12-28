import Foundation

/// One kind of file, for the ride that is being recorded and for all the others: what is written, and when.
struct Reel<File: RideFile> {
    let shelf: Shelf<File>
    /// The ride that is being recorded.
    private var tape: Tape<File>?
    /// Rides that ended while the disk was full, with readings that are not on it yet.
    private var left: [Tape<File>] = []

    init(_ shelf: Shelf<File>) { self.shelf = shelf }

    mutating func begin(_ new: Tape<File>) { tape = new }

    /// Writes when half a minute has come together. True like `write`.
    @discardableResult
    mutating func add(_ r: File.Reading) -> Bool {
        guard tape?.add(r) == true, tape?.isDue == true else { return false }
        return write()
    }

    /// If the disk refuses, the readings stay in hand and the next one tries again. True when rides that had ended were
    /// waiting, so that more rides may have a file now.
    @discardableResult
    mutating func write() -> Bool {
        let hadLeft = !left.isEmpty, shelf = shelf
        left.removeAll { shelf.save($0.file, of: $0.trip) }
        if let tape, tape.hasNews, shelf.save(tape.file, of: tape.trip) { self.tape?.wasSaved() }
        return hadLeft
    }

    mutating func end() {
        write()
        if let tape, tape.hasNews { left.append(tape) }
        tape = nil
    }

    mutating func delete(_ rides: [UUID]) {
        left.removeAll { rides.contains($0.trip) }
        rides.forEach(shelf.delete)
    }
}

/// What a ride records: its battery readings in Documents/power, its path in Documents/path. Both begin, end and are deleted
/// together, and one second is the same second in both. Each still has its own file and writes it in its own time.
struct RideReels {
    private(set) var power: Reel<RideSamples>
    private(set) var path: Reel<RidePath>

    init(folder: URL, keepOut: @escaping (URL) -> Void = Backups.keepOut) {
        power = Reel(PowerShelf(folder: folder.appendingPathComponent("power", isDirectory: true)))
        path = Reel(PathShelf(folder: folder.appendingPathComponent("path", isDirectory: true), keepOut: keepOut))
    }

    /// Also for a ride that an earlier start of the app began: it goes on with what is there, and gives that back. A damaged
    /// file is begun anew.
    @discardableResult
    mutating func begin(_ ride: Trip, wall: Date, clock: Double) -> (samples: RideSamples?, path: RidePath?) {
        let samples = power.shelf.load(ride.id), points = path.shelf.load(ride.id)
        power.begin(RideTape(trip: ride.id, start: ride.start, wall: wall, clock: clock, kept: samples, reached: points?.points.last?.t))
        path.begin(PathTape(trip: ride.id, start: ride.start, wall: wall, clock: clock, kept: points, reached: samples?.samples.last?.t))
        return (samples, points)
    }

    @discardableResult
    mutating func add(_ s: PowerSample) -> Bool { power.add(s) }
    @discardableResult
    mutating func add(_ p: PathPoint) -> Bool { path.add(p) }

    /// Both are asked, whatever the first one says.
    @discardableResult
    mutating func save() -> Bool { [power.write(), path.write()].contains(true) }

    mutating func end() {
        power.end()
        path.end()
    }

    mutating func delete(_ rides: [UUID]) {
        power.delete(rides)
        path.delete(rides)
    }

    /// Every ride there is. Files of others are what a crash between two deletions has left.
    func look(known: Set<UUID>) {
        power.shelf.deleteAll(except: known)
        path.shelf.deleteAll(except: known)
    }
}
