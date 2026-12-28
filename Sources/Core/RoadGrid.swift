import Foundation

/// A part of the screen, in points from the top left. The lower right edge belongs to the next one.
struct RoadArea: Equatable {
    var left, top, right, bottom: Double
    var width: Double { right - left }
    var height: Double { bottom - top }
    func contains(_ x: Double, _ y: Double) -> Bool { x >= left && x < right && y >= top && y < bottom }
    func overlaps(_ o: RoadArea) -> Bool { left < o.right && o.left < right && top < o.bottom && o.top < bottom }
}

/// The riding page from top to bottom: a row for the way back, the numbers, the next turn, the map, its legend, and the amp
/// limit. The numbers, the map and the slider each have their own part, so a finger is never on two of them.
struct RoadGrid {
    /// Between the speed and the numbers beside it.
    static let gap = 14.0
    /// The most that words of the numbers and the slider grow. The numbers themselves are as large as they can be.
    static let mostNote = 1.25
    /// Kept free along the bottom of the map: Apple's logo and the Legal link are there.
    static let legalHeight = 34.0
    /// "under" and "charging", before a number.
    static let beforeSize = 24.0, beforeGap = 4.0
    private static let row = 36.0

    /// "Back to the bike", and which map. Both only while standing. They reach a little over their row, for a finger.
    let back, look: RoadArea
    /// Speed, level, battery, amps. The only place where holding leaves the page.
    let numbers: RoadArea
    let turn: RoadArea?
    let map: RoadArea
    let legend: RoadArea?
    let limitWords: RoadArea
    let limit: RoadArea
    /// On the map, when it no longer follows.
    let center: RoadArea
    /// Beside it, only while standing: to look for a place, or to see the route.
    let search: RoadArea
    /// A picked place, in the part of the slider. Only while standing, so the map stays whole.
    let sheet, sheetClear, sheetGo, sheetMaps: RoadArea

    // Baselines.
    let rowLine, speed, unit, limitTitle, limitNote, sheetTitle, sheetInfo: Double
    /// Where the three numbers begin, and how much room they have.
    let column, room: Double
    let valueSize: Double
    private let speedRoom, speedHeight, step: Double

    init(_ layout: BladeLayout, hasTurn: Bool = false, hasLegend: Bool = false) {
        let isTall = layout.isTall, width = layout.width, margin = ScreenGrid.margin
        let start = layout.stageTop + Self.row, end = layout.stageTop + layout.stageHeight - (isTall ? 0 : 4)
        func full(_ top: Double, _ bottom: Double) -> RoadArea { RoadArea(left: 0, top: top, right: width, bottom: bottom) }

        back = RoadArea(left: 0, top: layout.stageTop - 8, right: width / 2, bottom: start)
        look = RoadArea(left: width / 2, top: layout.stageTop - 8, right: width, bottom: start)
        rowLine = layout.stageTop + 23

        numbers = full(start, start + (isTall ? 232 : 204))
        speedHeight = numbers.height - 50
        speed = numbers.top + 8 + speedHeight
        unit = speed + 31
        step = numbers.height / 3
        valueSize = (step - 32) / TextFit.cap
        // Counted from two digits, so the rest stays where it is when a third one comes. "50.2 A" beside it is 1.96 of its size.
        let two = TextFit.digit * 2 * speedHeight / TextFit.cap
        speedRoom = min(two, width - 2 * margin - Self.gap - 1.96 * valueSize)
        column = margin + speedRoom + Self.gap
        room = width - margin - column

        limit = full(end - 76, end)
        limitNote = limit.top - 8
        limitTitle = limitNote - 22
        limitWords = full(limitTitle - 28, limit.top)
        legend = hasLegend ? full(limitWords.top - 26, limitWords.top) : nil
        turn = hasTurn ? full(numbers.bottom, numbers.bottom + 56) : nil
        let map = full(turn?.bottom ?? numbers.bottom, legend?.top ?? limitWords.top)
        self.map = map
        center = RoadArea(left: width - 12 - 56, top: map.bottom - Self.legalHeight - 56, right: width - 12, bottom: map.bottom - Self.legalHeight)
        search = RoadArea(left: 12, top: center.top, right: 12 + 84, bottom: center.bottom)

        sheet = full(limitWords.top, limit.bottom)
        sheetTitle = sheet.top + 32
        sheetInfo = sheetTitle + 26
        sheetClear = RoadArea(left: width - margin - 56, top: sheet.top, right: width, bottom: sheet.top + 48)
        let line = margin + (width - 2 * margin) * 0.38
        sheetGo = RoadArea(left: margin, top: sheet.bottom - 56, right: line, bottom: sheet.bottom - 4)
        sheetMaps = RoadArea(left: line + 12, top: sheetGo.top, right: width - margin, bottom: sheetGo.bottom)
    }

    func speedSize(slots: Double) -> Double { TextFit.size(slots: slots, width: speedRoom, height: speedHeight) }

    /// The baselines of level, battery and amps.
    func caption(_ i: Int) -> Double { numbers.top + step * Double(i) + 19 }
    func value(_ i: Int) -> Double { numbers.top + step * Double(i + 1) - 6 }
    /// The line under the first two.
    func rule(_ i: Int) -> Double { numbers.top + step * Double(i + 1) + 2 }

    /// `number`: how wide it is for a size of 1. `before`: the word before it, with its gap.
    func valueSize(number: Double, before: Double) -> Double { min(valueSize, (room - before) / max(0.1, number)) }
}

/// "under 0.3 A" as the bike's own words, with the number apart, so that it can be large.
struct NumberWords: Equatable {
    var before: String?
    var number: String

    init(before: String?, number: String) { (self.before, self.number) = (before, number) }

    init(_ text: String) {
        let words = text.split(separator: " ")
        guard let i = words.firstIndex(where: { $0.contains { $0.isNumber } }), i > 0 else {
            self.init(before: nil, number: text)
            return
        }
        self.init(before: words[..<i].joined(separator: " "), number: words[i...].joined(separator: " "))
    }
}

/// Which fingers are where on the riding page. iOS gives a finger to the part it was put on until it lifts. This adds that a
/// hand resting on the numbers is no hold while another finger moves the map or the slider.
struct RoadTouches: Equatable {
    enum Zone { case numbers, map, limit }

    private var down: Set<Zone> = []
    /// Another finger was there too. Then the hold does not count any more until the one on the numbers lifts.
    private var isMixed = false

    /// The one second counts.
    var isHold: Bool { down == [.numbers] && !isMixed }
    /// Half a second on the map picks a spot, but not with a hand on something else.
    var isMapAlone: Bool { down == [.map] }

    mutating func set(_ zone: Zone, isDown: Bool) {
        if isDown { down.insert(zone) } else { down.remove(zone) }
        isMixed = down.contains(.numbers) && (isMixed || down.count > 1)
    }
}

/// Where the steps of the amp limit stand on a screen of this width.
struct LimitTrack {
    /// Wide enough for a glove, and for "Full".
    static let thumb = 68.0
    let width: Double

    private var first: Double { ScreenGrid.margin + Self.thumb / 2 }
    private var step: Double { (width - 2 * first) / Double(AmpLimit.steps.count - 1) }

    func x(_ i: Int) -> Double { first + step * Double(i) }
    func step(at x: Double) -> Int { min(AmpLimit.steps.count - 1, max(0, Int(((x - first) / step).rounded()))) }
    /// The thumb does not leave the screen.
    func thumb(at x: Double) -> Double { min(self.x(AmpLimit.steps.count - 1), max(first, x)) }
}

/// One finger on the slider. A step is told once, when it lifts, and never when it was taken away.
struct LimitSlide: Equatable {
    private(set) var finger: Double?

    mutating func down(_ x: Double, isOn: Bool) { finger = isOn ? x : nil }
    mutating func moved(_ x: Double) { if finger != nil { finger = x } }
    mutating func taken() { finger = nil }
    /// It can become grey under a finger.
    mutating func follow(isOn: Bool) { if !isOn { finger = nil } }

    /// The new step, or nil if there is none. `now`: the one that is there already.
    mutating func up(_ track: LimitTrack, from now: Int?) -> Int? {
        guard let x = finger else { return nil }
        finger = nil
        let i = track.step(at: x)
        return i == now ? nil : i
    }
}
