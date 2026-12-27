import Foundation

/// Something the bike said that stays on the screen when the connection ends, and then says so.
struct Kept<Value: Equatable>: Equatable {
    private(set) var value: Value?
    private var isLive = false

    init() {}

    /// Only what was said on this connection.
    var live: Value? { isLive ? value : nil }
    /// From the last connection. Also while the next one has not said it again.
    var isOld: Bool { value != nil && !isLive }

    mutating func heard(_ new: Value) {
        value = new
        isLive = true
    }

    mutating func linkEnded() { isLive = false }
}

enum OldReading {
    static let words = "from the last connection"
    /// The note under the display's build.
    static func build(isBlocked: Bool) -> String { (isBlocked ? "Not 221122, " : "Display build ") + words }
}

/// When the connection must not be cut, and neither the key nor the display changed.
enum LinkHold {
    /// Why not. Nil when nothing is in the way.
    static func reason(isAssistActive: Bool, isSendingCode: Bool) -> String? {
        if isAssistActive { return "Not while the wheelie assist is active." }
        return isSendingCode ? "Not while a lock code is being sent." : nil
    }
}
