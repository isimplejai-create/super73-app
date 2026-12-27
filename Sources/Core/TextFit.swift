import Foundation

/// How large numbers and words are.
enum TextFit {
    /// Saira Extra Condensed, for a size of 1: the room of one digit, the height of digits, and the width of a point.
    static let digit = 0.4, cap = 0.688, point = 0.6

    /// The largest size at which so many digits fit.
    static func size(slots: Double, width: Double, height: Double) -> Double {
        min(width / (max(1, slots) * digit), height / cap)
    }

    /// The room a number needs, counted in digits. `atLeast` keeps the size the same for 9 and 10.
    static func slots(_ text: String, atLeast least: Double) -> Double {
        max(least, text.reduce(0) { $0 + ($1.isNumber ? 1 : point) })
    }

    /// `scale` is how much larger than usual the person has set text. Up to the first step above the usual size, words
    /// fit in their places around the bike. Above it they go into one column that scrolls.
    static func needsColumn(scale: Double) -> Bool { scale > 1.15 }

    /// The most that words around the bike grow.
    static let mostPlaced = 1.12
    /// Up to here a name and its value, or two actions, stand beside each other. Larger ones stand below each other.
    static let mostBeside = 1.25

    /// How large text on the wheelie screen may get, from the height of the whole screen. After a fault the bar with STOP
    /// needs up to 577 points at the first accessibility size, and 459 one size smaller. A phone 667 high has 559 for it, one
    /// of 812 or more has at least 640. The small phone with its display zoomed is 568 high and narrower: 460 is not enough there
    /// for anything above the usual size.
    static func wheelieText(height: Double) -> WheelieText { height > 800 ? .accessibility1 : height >= 600 ? .xxxLarge : .usual }

    enum WheelieText { case usual, xxxLarge, accessibility1 }

    /// Text is never made smaller than designed: 15 points of this narrow font is the least that reads well.
    static func scale(_ scale: Double, atMost most: Double) -> Double { scale.clamped(1, most) }
}

/// One wheel of a counter, in digits: 9.25 is a quarter of the way from 9 to 0.
enum DigitRoll {
    /// Where the wheel turns to, to show `digit`, by the shorter way.
    static func target(from wheel: Double, to digit: Int) -> Double {
        let now = wheel.rounded()
        var step = (Double(digit) - now).truncatingRemainder(dividingBy: 10)
        if step > 5 { step -= 10 }
        if step < -5 { step += 10 }
        return now + step
    }

    static func shown(at wheel: Double) -> (upper: Int, lower: Int, part: Double) {
        let whole = wheel.rounded(.down)
        let digit = Int(whole.truncatingRemainder(dividingBy: 10) + 10) % 10
        return (digit, (digit + 1) % 10, wheel - whole)
    }

    static let damping = 20.0
    /// The last digit is the quickest, and each one to its left lands a little later (app.js, `Counter`).
    static func stiffness(fromRight place: Int) -> Double { max(60, 210 - 22 * Double(place)) }
}
