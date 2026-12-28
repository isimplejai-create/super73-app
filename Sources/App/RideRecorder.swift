import Foundation

/// Keeps what a ride records: battery readings in Documents/power and the path in Documents/path, one file each per ride.
/// All of it happens on its own queue, in the order it was asked for, so the screen and Bluetooth never wait for the disk.
/// What is written, and when, is in `RideReels`, where Linux can test it.
final class RideRecorder {
    private let queue = DispatchQueue(label: "super73.power", qos: .utility)
    /// Only on `queue`.
    private var reels: RideReels
    /// The rides that have readings, and those that have a file for a path, on the main queue, each time that changes.
    var onRides: (_ power: Set<UUID>, _ path: Set<UUID>) -> Void = { _, _ in }

    init(folder: URL) { reels = RideReels(folder: folder) }

    /// Also for a ride that an earlier start of the app began. `kept` then gets, on the main queue, what was there of its path.
    func begin(_ ride: Trip, clock: Double, kept: @escaping (RidePath, [PowerSample]) -> Void = { _, _ in }) {
        let wall = Date()
        // A ride that ended while the disk was full may still wait.
        save()
        queue.async {
            let old = self.reels.begin(ride, wall: wall, clock: clock)
            guard let path = old.path else { return }
            DispatchQueue.main.async { kept(path, old.samples?.samples ?? []) }
        }
    }

    func add(_ reading: PowerSample) { change { $0.add(reading) } }
    func add(_ point: PathPoint) { change { $0.add(point) } }

    /// The app goes to the back, where it can be closed without a word.
    func save() { change { $0.save() } }

    func end() {
        change {
            $0.end()
            return true
        }
    }

    func delete(_ rides: [UUID]) {
        change {
            $0.delete(rides)
            return true
        }
    }

    /// `known`: every ride there is, or nil when that is not certain. Then nothing is thrown away.
    func look(known: Set<UUID>?) {
        change {
            if let known { $0.look(known: known) }
            return true
        }
    }

    func load(_ ride: UUID) async -> RideSamples? { await read { $0.power.shelf.load(ride) } }
    func loadPath(_ ride: UUID) async -> RidePath? { await read { $0.path.shelf.load(ride) } }

    private func read<T>(_ what: @escaping (RideReels) -> T) async -> T {
        await withCheckedContinuation { done in queue.async { done.resume(returning: what(self.reels)) } }
    }

    /// `what` says whether other rides may have files now.
    private func change(_ what: @escaping (inout RideReels) -> Bool) {
        queue.async {
            guard what(&self.reels) else { return }
            let power = self.reels.power.shelf.rides, path = self.reels.path.shelf.rides
            DispatchQueue.main.async { self.onRides(power, path) }
        }
    }
}
