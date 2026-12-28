import Foundation

/// The phone's compass, for the map of the riding page only. It can speak ten times a second, so it goes straight to the map
/// and not through the model, where every screen would hear it.
final class Compass {
    /// Degrees from north, clockwise. Nil: not running, or it does not know.
    private(set) var degrees: Double?
    var onChange: (Double?) -> Void = { _ in }

    func heard(_ new: Double?) {
        guard new != degrees else { return }
        degrees = new
        onChange(new)
    }
}
