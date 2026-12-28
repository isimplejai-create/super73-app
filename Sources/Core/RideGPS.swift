import Foundation

/// What the one location manager may do while the phone is locked. Only a running ride needs it, and what is switched on for
/// it is switched back when it ends, wherever the app is then.
struct RideGPS {
    struct Setting: Equatable {
        /// `allowsBackgroundLocationUpdates`. iOS ends the app if this is set without "location" in UIBackgroundModes.
        var isInBackground: Bool
        /// `pausesLocationUpdatesAutomatically`. After such a pause nothing brings the updates back while the phone is locked.
        var pauses: Bool
    }

    private let usualPauses: Bool
    private var isOn = false

    /// `usualPauses`: how iOS had it before anybody touched it.
    init(usualPauses: Bool) { self.usualPauses = usualPauses }

    /// Call after every change of these. `isAllowed`: permission is there, and the app declares the background mode.
    /// It is only switched on in front: with permission while the app is used, updates cannot begin in the background.
    mutating func update(hasRide: Bool, isAllowed: Bool, isInFront: Bool) -> Setting {
        isOn = hasRide && isAllowed && (isInFront || isOn)
        return Setting(isInBackground: isOn, pauses: hasRide ? false : usualPauses)
    }
}
