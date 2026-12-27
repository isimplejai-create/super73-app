import Foundation

/// What the bike or the app said about the last step of the level. The same words twice are two answers, so whoever waits
/// for one watches `count` and not the words.
struct Notices: Equatable {
    private(set) var count = 0
    private(set) var words: String?
    private var isAway = false

    /// Nil when it was put away.
    var shown: String? { isAway ? nil : words }

    /// Nil means that the last step went well.
    mutating func heard(_ text: String?) {
        words = text
        isAway = false
        if text != nil { count += 1 }
    }

    /// News that no step asked for.
    mutating func tell(_ text: String) {
        words = text
        isAway = false
    }

    mutating func putAway() { isAway = true }

    /// A new step: a notice that still stands shows again, or the step would seem to do nothing.
    mutating func stepped() { isAway = false }
}
