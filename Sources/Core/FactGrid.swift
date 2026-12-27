import Foundation

/// Rides and Controller: a large number under the drawing, three lines about it, a fourth one apart from them, and what
/// you can do there. Baselines like those of ScreenGrid, counted up from the level control.
struct FactGrid {
    let caption, phraseCaption, big, bigSize, note, last, actions: Double
    private let first, step: Double

    init(_ layout: BladeLayout) {
        let isTall = layout.isTall, level = layout.levelY
        big = level - (isTall ? 296 : 241)
        bigSize = isTall ? 116 : 104
        caption = big - TextFit.cap * bigSize - 11
        phraseCaption = big - TextFit.cap * ScreenGrid.phrase - 16
        first = big + (isTall ? 42 : 36)
        step = isTall ? 31 : 25
        note = first + 2 * step + (isTall ? 20 : 18)
        last = note + (isTall ? 34 : 26)
        actions = level - (isTall ? 80 : 65)
    }

    func row(_ i: Int) -> Double { first + step * Double(i) }
}
