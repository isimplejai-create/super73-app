import Foundation

/// The list of rides, trips.json, in build 8's format. What is on disk is never replaced before it has been read, or
/// copied to a file beside it if it makes no sense.
struct TripFile {
    let folder: URL
    /// The rides on disk are in hand, or safe in a copy, so the list may be replaced.
    private var isSettled = false
    private var wasRead = false
    private let write: (Data, URL) -> Bool

    /// `write` is replaced only by the tests. `atomic` swaps in a finished file, so a full disk leaves the old one.
    init(folder: URL, write: @escaping (Data, URL) -> Bool = { (try? $0.write(to: $1, options: .atomic)) != nil }) {
        self.folder = folder
        self.write = write
    }

    private var url: URL { folder.appendingPathComponent("trips.json") }
    private func copy(_ n: Int) -> URL { folder.appendingPathComponent("trips-unreadable-\(n).json") }

    /// Every ride there ever was is in the list. If not, there may be battery readings of rides that it does not name.
    var isWhole: Bool { wasRead && !FileManager.default.fileExists(atPath: copy(1).path) }

    mutating func load() -> [Trip] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            isSettled = true
            return []
        }
        // It is there, but the phone may not have been unlocked since it was switched on.
        guard let data = try? Data(contentsOf: url) else { return [] }
        if let trips = try? JSONDecoder().decode([Trip].self, from: data) {
            isSettled = true
            wasRead = true
            return trips
        }
        isSettled = putAside(data)
        return []
    }

    /// One copy of each damaged list, however often the app is opened.
    private func putAside(_ data: Data) -> Bool {
        var n = 1
        while FileManager.default.fileExists(atPath: copy(n).path) {
            if (try? Data(contentsOf: copy(n))) == data { return true }
            n += 1
        }
        return write(data, copy(n))
    }

    /// The list as it is on disk now, or nil if it could not be saved. It is longer than `trips` when the old list can be
    /// read only now.
    mutating func save(_ trips: [Trip]) -> [Trip]? {
        var all = trips
        if !isSettled {
            all += load().filter { old in !trips.contains { $0.id == old.id } }
            guard isSettled else { return nil }
        }
        guard let data = try? JSONEncoder().encode(all), write(data, url) else { return nil }
        return all
    }
}

/// What is not in the list on disk yet, because the disk was full: rides that have ended, and rides that were deleted.
struct UnsavedRides {
    static let retryEvery = 10.0
    fileprivate static let currentKey = "trip.current", waitingKey = "trips.unsaved"

    /// Rides that have ended, newest first.
    private(set) var rides: [Trip] = []
    /// Rides that the list on disk may still have. Until it is saved without them, their readings stay too.
    private var deleted: [UUID] = []
    /// When the list could not be saved. Nil when it was.
    private var failedAt: Double?

    init(_ rides: [Trip] = []) { self.rides = rides }

    mutating func add(_ ride: Trip) { rides.insert(ride, at: 0) }
    mutating func forget(_ gone: [UUID]) {
        rides.removeAll { gone.contains($0.id) }
        deleted += gone
    }

    /// The list as it is in hand was saved or not. Gives back the rides whose readings nobody needs from now on.
    mutating func tried(isSaved: Bool, now: Double) -> [UUID] {
        failedAt = isSaved ? nil : now
        guard isSaved else { return [] }
        defer { deleted = [] }
        rides = []
        return deleted
    }

    func isDue(at now: Double) -> Bool {
        guard let failedAt else { return !rides.isEmpty }
        return now - failedAt >= Self.retryEvery || now < failedAt
    }

    /// `trip.current` has room for one ride, and build 8 reads it too. The running one goes first, or else the newest that
    /// waits. All that wait are in the other key as well, and that is written first: wherever the app is closed, none is
    /// only in the place that another ride takes. `set` gets nil for a key that has to go.
    func write(running: Trip?, set: (_ key: String, _ value: Data?) -> Void) {
        set(Self.waitingKey, rides.isEmpty ? nil : try? JSONEncoder().encode(rides))
        set(Self.currentKey, (running ?? rides.first).flatMap { try? JSONEncoder().encode($0) })
    }
}

/// What a new start of the app makes of what was kept.
struct RidesAtStart {
    let trips: [Trip]
    let running: Trip?
    let unsaved: [Trip]

    init(saved: [Trip], read: (_ key: String) -> Data?) {
        self.init(saved: saved,
                  current: read(UnsavedRides.currentKey).flatMap { try? JSONDecoder().decode(Trip.self, from: $0) },
                  others: read(UnsavedRides.waitingKey).flatMap { try? JSONDecoder().decode([Trip].self, from: $0) } ?? [])
    }

    /// The app can have been closed between any two writes, so a ride can be in all three. It counts once: as saved, or
    /// else as ended, or else as running.
    init(saved: [Trip], current: Trip?, others: [Trip]) {
        var seen: Set<UUID> = []
        let list = saved.filter { seen.insert($0.id).inserted }
        let kept = [current].compactMap { $0 } + others
        unsaved = kept.filter { $0.end != nil && seen.insert($0.id).inserted }
        running = kept.first { $0.end == nil && !seen.contains($0.id) }
        trips = unsaved + list
    }
}
