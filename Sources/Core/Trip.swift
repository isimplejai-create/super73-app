import Foundation

/// One ride in the ride log. Saved in trips.json exactly as build 8 does, so either app can read the other's rides.
struct Trip: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date?
    var meters: Double = 0
    var maxSpeedMps: Double = 0
    var socStart: Int?
    var socEnd: Int?
    var secondsByAssist: [Double] = [0, 0, 0, 0, 0]

    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }
    var mainAssist: Int? {
        guard let m = secondsByAssist.max(), m > 0 else { return nil }
        return secondsByAssist.firstIndex(of: m)
    }
    var batteryUsed: Int? {
        guard let a = socStart, let b = socEnd else { return nil }
        return a - b
    }
}
