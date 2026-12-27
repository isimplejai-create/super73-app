import Foundation

/// Puts things side by side until a line is full. For words and for buttons.
enum LineBreaks {
    /// From one baseline to the next, for a size of 1.
    static let step = 1.22
    /// Between words, for a size of 1.
    static let space = 0.16

    /// A thing that is wider than the line gets one of its own.
    static func lines(_ widths: [Double], space: Double, width: Double) -> [[(index: Int, x: Double, width: Double)]] {
        var lines: [[(index: Int, x: Double, width: Double)]] = []
        var x = 0.0
        for (i, wide) in widths.enumerated() {
            if lines.isEmpty || (x > 0 && x + wide > width) {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append((index: i, x: x, width: wide))
            x += wide + space
        }
        return lines
    }
}

/// The words at the top left: a pointer, the state of the connection, and beside it a name or a hint if there is room.
struct LinkWords {
    static let gap = 7.0
    /// Kept free before "Take apart".
    private static let quiet = 12.0

    let showsAside: Bool
    let width: Double
    /// False if even the state alone is too long. No state is, today.
    let fits: Bool

    /// `apart` is how wide the button at the right is.
    static func room(_ layout: BladeLayout, apart: Double) -> Double {
        layout.width - 2 * ScreenGrid.margin - apart - quiet
    }

    init(room: Double, scale: Double, label: Double, aside: Double?) {
        let alone = 8 * scale + Self.gap + label
        let both = aside.map { alone + Self.gap + $0 }
        showsAside = both.map { $0 <= room } ?? false
        width = showsAside ? both ?? alone : alone
        fits = alone <= room
    }
}
