import Foundation

/// A file with what was recorded during one ride: its battery readings, or its path.
protocol RideFile: Decodable {
    associatedtype Reading
    /// The name of the list in the file.
    static var list: String { get }
    /// A ride that recorded nothing gets a file too, which says so.
    static var keepsEmpty: Bool { get }
    /// Seconds since the ride began.
    static var time: WritableKeyPath<Reading, Double> { get }
    static func text(_ r: Reading) -> String
    var tripID: UUID { get }
    var readings: [Reading] { get }
    /// Nothing in it is impossible.
    var isSound: Bool { get }
}

extension RideFile {
    var isSound: Bool { true }

    /// Nil for anything that is not this ride's readings in order: then the ride has none.
    static func read(_ data: Data, of trip: UUID) -> Self? {
        guard let ride = try? JSONDecoder().decode(Self.self, from: data), ride.tripID == trip, ride.isSound,
              zip(ride.readings, ride.readings.dropFirst()).allSatisfy({ $0[keyPath: time] < $1[keyPath: time] }) else { return nil }
        return ride
    }
}

extension RideSamples: RideFile {
    static let list = "samples", keepsEmpty = false
    static var time: WritableKeyPath<PowerSample, Double> { \.t }
    static func text(_ s: PowerSample) -> String { "{\"t\":\(s.t),\"mV\":\(s.mV),\"mA\":\(s.mA)}" }
    var readings: [PowerSample] { samples }
}

extension RidePath: RideFile {
    static let list = "points", keepsEmpty = true
    static var time: WritableKeyPath<PathPoint, Double> { \.t }
    /// Six digits of a degree are 11 cm, far better than GPS.
    static func text(_ p: PathPoint) -> String {
        func short(_ x: Double, _ k: Double) -> Double { (x * k).rounded() / k }
        return "{\"t\":\(p.t),\"lat\":\(short(p.lat, 1e6)),\"lon\":\(short(p.lon, 1e6))"
            + (p.mps.map { ",\"mps\":\(short($0, 100))" } ?? "") + (p.brk ? ",\"brk\":true}" : "}")
    }
    var readings: [PathPoint] { points }
    var isSound: Bool { points.allSatisfy(\.spot.isValid) }
}

typealias RideTape = Tape<RideSamples>
typealias PathTape = Tape<RidePath>

/// The readings of the ride that is being recorded, kept as the text of the file they go into. So a write is a copy, not a
/// new encoding of hours of readings.
///
/// Time in the file is seconds since the ride began. The readings come with the app's own clock, which begins again with
/// every start of the app and of the phone. The phone's wall clock joins the pieces, once per piece, because within a
/// piece it could be set to another time.
struct Tape<File: RideFile> {
    static var saveEvery: Double { 30 }

    let trip: UUID
    private var text: Data
    /// From the app's clock to seconds since the ride began.
    private let shift: Double
    /// The last reading, in the file's time.
    private var last: Double?
    /// The first reading that is not on disk yet.
    private var firstNew: Double?
    /// There is nothing on disk, and an empty file would say something.
    private var isBlank: Bool

    /// `wall` and `clock` are the same moment, now. `kept` is what an app that was closed during the ride has left, and
    /// `reached` how far the ride's other file goes, so that both go on with the same time.
    init(trip: UUID, start: Date, wall: Date, clock: Double, kept: File?, reached: Double? = nil) {
        self.trip = trip
        last = kept?.readings.last?[keyPath: File.time]
        isBlank = File.keepsEmpty && kept == nil
        var now = max(0, wall.timeIntervalSince(start))
        // The wall clock was set back. How long it was is not known, only that the line has to break there.
        if let end = [last, reached].compactMap({ $0 }).max(), now <= end { now = end + PowerLog.gap }
        shift = now - clock
        text = Data("{\"tripID\":\"\(trip.uuidString)\",\"\(File.list)\":[".utf8)
        for (i, r) in (kept?.readings ?? []).enumerated() { write(r, isFirst: i == 0) }
    }

    /// False, and nothing changes, for a reading that is not later than the last one.
    @discardableResult
    mutating func add(_ r: File.Reading) -> Bool {
        let t = ((r[keyPath: File.time] + shift) * 1000).rounded() / 1000
        guard t.isFinite, t > last ?? -.infinity else { return false }
        var r = r
        r[keyPath: File.time] = t
        write(r, isFirst: last == nil)
        last = t
        if firstNew == nil { firstNew = t }
        return true
    }

    private mutating func write(_ r: File.Reading, isFirst: Bool) {
        if !isFirst { text.append(UInt8(ascii: ",")) }
        text.append(contentsOf: File.text(r).utf8)
    }

    /// Something was heard that is not on disk.
    var hasNews: Bool { firstNew != nil || isBlank }
    var isDue: Bool {
        guard let firstNew, let last else { return false }
        return last - firstNew >= Self.saveEvery
    }
    mutating func wasSaved() {
        firstNew = nil
        isBlank = false
    }

    var file: Data { text + Data("]}".utf8) }
}

typealias PowerShelf = Shelf<RideSamples>
typealias PathShelf = Shelf<RidePath>

/// The folder with one such file per ride. trips.json knows nothing of it, so build 8 can still read that.
struct Shelf<File: RideFile> {
    let folder: URL
    /// Marks the folder before each file, and each file after it was written: the mark goes with the file that is replaced.
    private let keepOut: ((URL) -> Void)?

    init(folder: URL, keepOut: ((URL) -> Void)? = nil) {
        self.folder = folder
        self.keepOut = keepOut
    }

    private func file(_ trip: UUID) -> URL { folder.appendingPathComponent(trip.uuidString + ".json") }

    func load(_ trip: UUID) -> File? {
        (try? Data(contentsOf: file(trip))).flatMap { File.read($0, of: trip) }
    }

    /// `atomic` writes another file and swaps the two, so there is a whole file at every moment.
    func save(_ data: Data, of trip: UUID) -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            keepOut?(folder)
            try data.write(to: file(trip), options: .atomic)
            keepOut?(file(trip))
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

/// Keeps a file or a folder of this phone out of its backups, in iCloud and on a computer.
enum Backups {
    static func keepOut(_ url: URL) {
        #if canImport(Darwin)
        var url = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        #endif
    }
}
