import Foundation

/// Keeps the battery readings of a ride in Documents/power, one file per ride. All of it happens on its own queue, in
/// the order it was asked for, so the screen and Bluetooth never wait for the disk. What is written, and when, is in
/// `RideTape` and `PowerShelf`, where Linux can test it.
final class RideRecorder {
    private let queue = DispatchQueue(label: "super73.power", qos: .utility)
    private let shelf: PowerShelf
    /// The ride that is being recorded. Only on `queue`.
    private var tape: RideTape?
    /// Rides that ended while the disk was full, with readings that are not on it yet. Only on `queue`.
    private var left: [RideTape] = []
    /// The rides that have readings, on the main queue, each time that changes.
    var onRides: (Set<UUID>) -> Void = { _ in }

    init(folder: URL) { shelf = PowerShelf(folder: folder) }

    /// Also for a ride that an earlier start of the app began: it goes on with the readings that are there. A damaged
    /// file is begun anew.
    func begin(_ ride: Trip, clock: Double) {
        let wall = Date()
        queue.async {
            self.write()
            self.tape = RideTape(trip: ride.id, start: ride.start, wall: wall, clock: clock, kept: self.shelf.load(ride.id))
        }
    }

    func add(_ reading: PowerSample) {
        queue.async {
            guard self.tape?.add(reading) == true, self.tape?.isDue == true else { return }
            self.write()
        }
    }

    /// The app goes to the back, where it can be closed without a word.
    func save() { queue.async { self.write() } }

    func end() {
        queue.async {
            self.write()
            if let tape = self.tape, tape.hasNews { self.left.append(tape) }
            self.tape = nil
            self.tell()
        }
    }

    func delete(_ rides: [UUID]) {
        queue.async {
            self.left.removeAll { rides.contains($0.trip) }
            rides.forEach(self.shelf.delete)
            self.tell()
        }
    }

    /// `known`: every ride there is, or nil when that is not certain. Then nothing is thrown away.
    func look(known: Set<UUID>?) {
        queue.async {
            if let known { self.shelf.deleteAll(except: known) }
            self.tell()
        }
    }

    func load(_ ride: UUID) async -> RideSamples? {
        await withCheckedContinuation { done in queue.async { done.resume(returning: self.shelf.load(ride)) } }
    }

    /// If the disk refuses, the readings stay in hand and the next one tries again.
    private func write() {
        if !left.isEmpty {
            left.removeAll { shelf.save($0.file, of: $0.trip) }
            tell()
        }
        guard let tape, tape.hasNews, shelf.save(tape.file, of: tape.trip) else { return }
        self.tape?.wasSaved()
    }

    private func tell() {
        let rides = shelf.rides
        DispatchQueue.main.async { self.onRides(rides) }
    }
}
