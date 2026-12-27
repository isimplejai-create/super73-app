import Foundation

/// The one rule for the phone's idle timer. Build 8's wheelie screen also sets it, whenever SwiftUI makes it come and go,
/// so what the phone does is compared with what is wanted after each change and once a second.
enum StayAwake {
    static func wanted(isRiding: Bool, isWheelieOpen: Bool) -> Bool { isRiding || isWheelieOpen }

    /// What to set. Nil when it is right already.
    static func change(from isAwake: Bool, isRiding: Bool, isWheelieOpen: Bool) -> Bool? {
        let wanted = wanted(isRiding: isRiding, isWheelieOpen: isWheelieOpen)
        return wanted == isAwake ? nil : wanted
    }
}
