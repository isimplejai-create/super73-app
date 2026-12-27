import Foundation

/// Where the words of each place stand, as baselines in points from the top of the screen. Everything is counted from the
/// drawing or from the level line, so words, bike and ruler keep together on every iPhone.
struct ScreenGrid {
    static let margin = 18.0
    /// The size of words that stand where a number would be.
    static let phrase = 46.0

    /// The line at the top: the connection and "Take apart".
    let topLine: Double

    // Bike. The speed stands beside the front wheel, above the headlight.
    let advice, actions, speedCaption, speed, speedSize, display, displayNote: Double
    /// Beside the rear wheel, under the seat.
    let amps: Double
    /// Three columns under the bike.
    let rowRule, rowCaption, row: Double
    /// What the level control has to say.
    let levelLine: Double
    /// The measurement of the seat, where there is room for it.
    let seatLine: Double?
    let columns: [Double]

    // Power.
    let powerCaption, power, powerSize, phraseCaption, energy, range, estimateNote: Double
    let chart: ChartFrame

    // Battery.
    let batteryCaption, battery, batterySize, batteryNote: Double
    private let firstEntry, entryStep: Double

    /// False when the connection needs so much room that nothing readable is left for the speed.
    let showsSpeed: Bool
    /// A smaller number than this is no longer the biggest thing around it.
    static let leastSpeed = 40.0
    /// From one row of the connection's buttons to the next.
    static let actionStep = 44.0
    /// How wide those rows may be: up to where the ruler's light begins to matter.
    static func actionRoom(_ layout: BladeLayout) -> Double { layout.rulerX - 20 - margin }

    /// `asksForLink`: the connection needs advice and its buttons, and the speed makes room for them. `scale` is how much
    /// larger than usual words are.
    init(_ layout: BladeLayout, asksForLink: Bool, adviceLines: Int = 1, actionRows: Int = 1, scale: Double = 1) {
        let isTall = layout.isTall, level = layout.levelY
        topLine = layout.stageTop + 30
        advice = topLine + 22
        actions = topLine + 56 + Double(max(1, adviceLines) - 1) * LineBreaks.step * 17 * scale

        let lastRow = actions + Double(max(1, actionRows) - 1) * Self.actionStep
        speedCaption = asksForLink ? lastRow + (isTall ? 34 : 26) : topLine + (isTall ? 32 : 24)
        let top = speedCaption + (isTall ? 10 : 7), lamp = layout.rulerY(1.065), under = isTall ? 24.0 : 19
        let fender = layout.rulerX - 0.645 * layout.scale
        speedSize = max(0, TextFit.size(slots: 2, width: fender - 4 - Self.margin,
                                        height: asksForLink ? lamp - 4 - top : lamp - 5 - under - top))
        showsSpeed = speedSize >= Self.leastSpeed
        speed = top + TextFit.cap * speedSize
        display = speed + under
        displayNote = display + 16

        amps = layout.rulerY(-0.318) - (isTall ? 1 : 8)
        rowRule = level - (isTall ? 106 : 97)
        rowCaption = level - (isTall ? 87 : 82)
        row = level - (isTall ? 62 : 59)
        columns = [Self.margin, layout.width * 0.398, layout.width * 0.618]
        levelLine = level - 38
        seatLine = isTall ? layout.rulerY(-0.318) + 10 : nil

        let bottom = level - (isTall ? 176 : 155)
        chart = ChartFrame(x0: Self.margin, y0: bottom - (isTall ? 170 : 96), x1: layout.rulerX - 14, y1: bottom)
        power = chart.y0 - 22
        powerSize = isTall ? 116 : 104
        powerCaption = power - TextFit.cap * powerSize - 11
        phraseCaption = power - TextFit.cap * Self.phrase - 16
        energy = bottom + (isTall ? 50 : 43)
        range = energy + (isTall ? 29 : 24)
        estimateNote = range + (isTall ? 23 : 19)

        battery = level - (isTall ? 278 : 225)
        batterySize = isTall ? 132 : 112
        batteryCaption = battery - TextFit.cap * batterySize - 11
        batteryNote = battery + (isTall ? 24 : 20)
        firstEntry = battery + (isTall ? 62 : 48)
        entryStep = isTall ? 32 : 26
    }

    /// Why there is no CSV: two lines at the foot of the chart, right above the button.
    static func notWritten(_ chart: ChartFrame, scale: Double) -> Double { chart.y1 - 10 - LineBreaks.step * 17 * scale }

    /// From the baseline of a value up to that of its label.
    var cellStep: Double { row - rowCaption }

    func entry(_ i: Int) -> Double { firstEntry + entryStep * Double(i) }
    /// Under the last of the four.
    var entryNote: Double { entry(3) + 18 }
}

/// The riding screen: as large as fits.
struct RidingGrid {
    static let margin = 14.0
    let speed, speedSize, unit, pair, pairSize, pairCaption, amps: Double
    /// What a finger is told while it is down.
    let hold: Double

    init(_ layout: BladeLayout, slots: Double) {
        let isTall = layout.isTall, bottom = layout.stageTop + layout.stageHeight
        speedSize = TextFit.size(slots: slots, width: layout.width - 2 * Self.margin, height: layout.stageHeight * 0.49)
        // Counted from the size of two digits, so the rest stays where it is when a third one comes.
        let two = TextFit.size(slots: 2, width: layout.width - 2 * Self.margin, height: layout.stageHeight * 0.49)
        speed = layout.stageTop + (isTall ? 26 : 16) + TextFit.cap * two
        unit = speed + (isTall ? 40 : 32)
        amps = bottom - (isTall ? 40 : 18)
        // "+4" and "100%" side by side are 2.52 times their size wide, and need air between them.
        pairSize = min(isTall ? 132 : 108, (layout.width - 2 * ScreenGrid.margin - 8 - 26) / 2.52)
        pairCaption = amps - (isTall ? 74 : 48)
        pair = pairCaption - (isTall ? 30 : 26)
        hold = (unit + pair - TextFit.cap * pairSize) / 2 + 8
    }
}

extension BladeLayout {
    /// There is room for larger numbers and a line more.
    var isTall: Bool { stageHeight > 700 }
}
