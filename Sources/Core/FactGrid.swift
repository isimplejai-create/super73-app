import Foundation

/// Rides and Controller: a large number under the drawing, three lines about it, a fourth one apart from them, and what
/// you can do there. Baselines like those of ScreenGrid, counted up from the level control.
struct FactGrid {
    /// Between actions that stand in a row.
    static let between = 14.0

    let caption, phraseCaption, big, bigSize, note, last, lastNote, actions: Double
    private let first, step, end: Double

    init(_ layout: BladeLayout) {
        let isTall = layout.isTall, level = layout.levelY
        big = level - (isTall ? 296 : 241)
        bigSize = isTall ? 116 : 104
        caption = big - TextFit.cap * bigSize - 11
        phraseCaption = big - TextFit.cap * ScreenGrid.phrase - 16
        end = level - 38
        first = big + (isTall ? 42 : 36)
        step = isTall ? 31 : 25
        note = first + 2 * step + (isTall ? 20 : 18)
        last = note + (isTall ? 34 : 26)
        lastNote = last + (isTall ? 20 : 17)
        actions = level - (isTall ? 80 : 65)
    }

    /// The drawing sinks into the dark over this share of the way down to the level control.
    static let sinks = 0.16

    /// Where that begins, so that the dark is whole where the caption does.
    func sinking(to caption: Double) -> Double {
        let top = caption - TextFit.cap * 20 * TextFit.mostPlaced - 2
        return (top - Self.sinks * end) / (1 - Self.sinks)
    }

    func row(_ i: Int) -> Double { first + step * Double(i) }

    /// How large the number is, so that its unit fits beside it.
    func size(of number: String, room: Double, unit: Double) -> Double {
        let left = unit > 0 ? room - unit - 8 : room
        return min(bigSize, TextFit.size(slots: TextFit.slots(number, atLeast: 3), width: left, height: 1000))
    }
}
