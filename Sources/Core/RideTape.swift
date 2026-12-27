import Foundation

/// The battery readings of the ride that is being recorded, kept as the text of the file they go into. So a write is a
/// copy, not a new encoding of hours of readings.
///
/// Time in the file is seconds since the ride began. The readings come with the app's own clock, which begins again with
/// every start of the app and of the phone. The phone's wall clock joins the pieces, once per piece, because within a
/// piece it could be set to another time.
struct RideTape {
    static let saveEvery = 30.0

    let trip: UUID
    private var text: Data
    /// From the app's clock to seconds since the ride began.
    private let shift: Double
    /// The last reading, in the file's time.
    private var last: Double?
    /// The first reading that is not on disk yet.
    private var firstNew: Double?

    /// `wall` and `clock` are the same moment, now. `kept` is what an app that was closed during the ride has left.
    init(trip: UUID, start: Date, wall: Date, clock: Double, kept: RideSamples?) {
        self.trip = trip
        last = kept?.samples.last?.t
        var now = max(0, wall.timeIntervalSince(start))
        // The wall clock was set back. How long it was is not known, only that the line has to break there.
        if let last, now <= last { now = last + PowerLog.gap }
        shift = now - clock
        text = Data("{\"tripID\":\"\(trip.uuidString)\",\"samples\":[".utf8)
        for (i, s) in (kept?.samples ?? []).enumerated() { write(s, isFirst: i == 0) }
    }

    /// False, and nothing changes, for a reading that is not later than the last one.
    @discardableResult
    mutating func add(_ s: PowerSample) -> Bool {
        let t = ((s.t + shift) * 1000).rounded() / 1000
        guard t.isFinite, t > last ?? -.infinity else { return false }
        write(PowerSample(t: t, mV: s.mV, mA: s.mA), isFirst: last == nil)
        last = t
        if firstNew == nil { firstNew = t }
        return true
    }

    private mutating func write(_ s: PowerSample, isFirst: Bool) {
        text.append(contentsOf: "\(isFirst ? "" : ","){\"t\":\(s.t),\"mV\":\(s.mV),\"mA\":\(s.mA)}".utf8)
    }

    /// Something was heard that is not on disk.
    var hasNews: Bool { firstNew != nil }
    var isDue: Bool {
        guard let firstNew, let last else { return false }
        return last - firstNew >= Self.saveEvery
    }
    mutating func wasSaved() { firstNew = nil }

    var file: Data { text + Data("]}".utf8) }
}

extension RideSamples {
    /// Nil for anything that is not this ride's readings in order: then the ride has no amps.
    static func read(_ data: Data, of trip: UUID) -> RideSamples? {
        guard let ride = try? JSONDecoder().decode(RideSamples.self, from: data), ride.tripID == trip,
              zip(ride.samples, ride.samples.dropFirst()).allSatisfy({ $0.t < $1.t }) else { return nil }
        return ride
    }
}

/// The folder with one file of battery readings per ride. trips.json knows nothing of it, so build 8 can still read that.
struct PowerShelf {
    let folder: URL

    private func file(_ trip: UUID) -> URL { folder.appendingPathComponent(trip.uuidString + ".json") }

    func load(_ trip: UUID) -> RideSamples? {
        (try? Data(contentsOf: file(trip))).flatMap { RideSamples.read($0, of: trip) }
    }

    /// `atomic` writes another file and swaps the two, so there is a whole file at every moment.
    func save(_ data: Data, of trip: UUID) -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file(trip), options: .atomic)
            return true
        } catch { return false }
    }

    func delete(_ trip: UUID) { try? FileManager.default.removeItem(at: file(trip)) }

    /// Clears up what a crash between two deletions has left.
    func deleteAll(except known: Set<UUID>) { rides.subtracting(known).forEach(delete) }

    /// The rides that have a file.
    var rides: Set<UUID> {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return Set(files.filter { $0.pathExtension == "json" }
            .compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
    }
}
