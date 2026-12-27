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

/// Rides that have ended and are not in the list on disk, because the disk was full. They are kept where the running
/// ride is kept, until the list is saved.
struct UnsavedRides {
    static let retryEvery = 10.0

    /// Newest first.
    private(set) var rides: [Trip] = []
    /// When the list could not be saved. Nil when it was.
    private var failedAt: Double?

    init(_ rides: [Trip] = []) { self.rides = rides }

    mutating func add(_ ride: Trip) { rides.insert(ride, at: 0) }
    mutating func forget(_ gone: [UUID]) { rides.removeAll { gone.contains($0.id) } }

    /// The list, with all of them in it, was saved or not.
    mutating func tried(isSaved: Bool, now: Double) {
        failedAt = isSaved ? nil : now
        if isSaved { rides = [] }
    }

    func isDue(at now: Double) -> Bool {
        guard let failedAt else { return !rides.isEmpty }
        return now - failedAt >= Self.retryEvery || now < failedAt
    }

    /// `current` goes into `trip.current`, which build 8 reads too. It has room for one, and a running ride goes first.
    func kept(running: Trip?) -> (current: Trip?, others: [Trip]) {
        running == nil ? (rides.first, Array(rides.dropFirst())) : (running, rides)
    }
}

/// What a new start of the app makes of what was kept.
struct RidesAtStart {
    let trips: [Trip]
    let running: Trip?
    let unsaved: [Trip]

    init(saved: [Trip], current: Trip?, others: [Trip]) {
        // The app can have been closed between saving a ride and forgetting that it was kept.
        let kept = ([current].compactMap { $0 } + others).filter { ride in !saved.contains { $0.id == ride.id } }
        running = kept.first { $0.end == nil }
        unsaved = kept.filter { $0.end != nil }
        trips = unsaved + saved
    }
}
