import SwiftUI

/// Inside the battery: its charge and what it gives, each with what the number is worth.
struct BatteryPlace: View {
    @EnvironmentObject private var model: AppModel
    let layout: BladeLayout
    let column: Bool
    let end: ColumnEnd
    let apart: ApartButton

    /// At this percentage and below, the battery is called low.
    static let low = 20

    private var unit: SpeedUnit { model.settings.unit }

    var body: some View {
        if column { stacked } else { placed(ScreenGrid(layout, asksForLink: false)) }
    }

    private func placed(_ g: ScreenGrid) -> some View {
        let width = layout.rulerX - Blade.gutter - Blade.margin
        return ZStack {
            Settle(layout: layout, from: g.batteryCaption - 34)
            Words(caption, Blade.Size.row).pinned(Blade.margin, g.batteryCaption)
            big(g.batterySize).pinned(Blade.margin - 2, g.battery)
            Words("from the display, unverified", Blade.Size.note).pinned(Blade.margin, g.batteryNote)
            ForEach(Array(entries.enumerated()), id: \.offset) { i, entry in
                Entry(label: entry.0, value: entry.1).pinned(Blade.margin, g.entry(i), width: width)
            }
            Words(Self.rangeNote, Blade.Size.note).pinned(Blade.margin, g.entryNote)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func big(_ size: Double) -> some View {
        if let percent = model.liveBatteryPct {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                RollingNumber(text: String(percent), size: size)
                Text("%").font(Blade.font(Blade.Size.unit)).foregroundStyle(Blade.muted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(caption), from the display, unverified")
            .accessibilityValue("\(percent) percent")
        } else {
            Text("no reading").font(Blade.font(Blade.Size.phrase, .medium)).foregroundStyle(Blade.muted)
        }
    }

    private var stacked: some View {
        Column(layout: layout, end: end) {
            Words(caption, Blade.Size.row)
            big(Blade.Size.columnNumber)
            Words("from the display, unverified", Blade.Size.note)
            ForEach(Array(entries.enumerated()), id: \.offset) { i, entry in
                Entry(label: entry.0, value: entry.1, note: i == 3 ? Self.rangeNote : nil)
            }
            apart
        }
    }

    private static let rangeNote = "the display's own estimate"

    private var caption: String {
        if model.reading?.isCharging == true { return "Battery, charging" }
        return (model.liveBatteryPct ?? 100) <= Self.low ? "Battery, low" : "Battery"
    }

    private var entries: [(String, String)] {
        let all = [PowerSeries.volts, .amps, .watts].map { s -> (String, String) in
            (s == .amps ? "Battery amps" : s.rawValue.capitalized, model.reading.map(s.full) ?? "no reading")
        }
        let range = model.displayRangeKm.map { "\(fmt(unit.distance(meters: Double($0) * 1000), 0)) \(unit.distanceLabel)" }
        return all + [("Display range", range ?? "no reading")]
    }
}
