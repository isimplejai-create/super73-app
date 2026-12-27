import Foundation

/// Rides that were deleted and can still come back. Until they are taken out of here, nothing on disk has changed, so a
/// crash or a killed app loses none of them.
struct RideBin: Equatable {
    static let seconds = 5.0

    private(set) var rides: [UUID] = []
    private var since: Double?

    /// `now` is on the app's one clock. Another ride makes all of them wait on.
    mutating func put(_ ride: UUID, now: Double) {
        rides.append(ride)
        since = now
    }

    mutating func undo() { self = RideBin() }

    /// True as well when the clock went back, or a ride could wait for hours.
    func isOver(at now: Double, after seconds: Double = seconds) -> Bool {
        guard let since else { return false }
        return now - since >= seconds || now < since
    }

    /// The rides that are to be deleted for good now.
    mutating func empty() -> [UUID] {
        defer { self = RideBin() }
        return rides
    }
}
