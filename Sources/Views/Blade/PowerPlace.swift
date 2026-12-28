import SwiftUI
import UIKit

/// At the motor: what the battery gives now, the last minute of it, and what a mile costs.
struct PowerPlace: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.wordScale) private var scale
    let layout: BladeLayout
    let accent: Color
    let column: Bool
    let end: ColumnEnd
    let apart: ApartButton
    @State private var series = PowerSeries.amps
    @State private var scrubbed: PowerSample?
    @State private var shared: SharedFile?
    /// The last CSV could not be written. The words stay for a moment.
    @State private var isUnwritten = false

    private var unit: SpeedUnit { model.settings.unit }
    /// The finger's reading, or else the bike's latest. Both are real ones.
    private var reading: PowerSample? { scrubbed ?? model.reading }

    var body: some View {
        Group {
            if column { stacked } else { placed(ScreenGrid(layout, asksForLink: false)) }
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .onChange(of: model.road.isOpen) { _, isOpen in if isOpen { shared = nil; scrubbed = nil } }
        .task(id: isUnwritten) {
            guard isUnwritten else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { isUnwritten = false }
        }
    }

    // MARK: - Around the motor

    private func placed(_ g: ScreenGrid) -> some View {
        let right = g.chart.x1
        // Up to the letters.
        let room = right - 116 - Blade.margin
        return ZStack {
            Settle(layout: layout, from: g.powerCaption - 34)
            Words(caption, Blade.Size.row).pinned(Blade.margin, isPhrase ? g.phraseCaption : g.powerCaption).allowsHitTesting(false)
            big(g.powerSize, width: room).pinned(Blade.margin - 1, g.power, width: room)
            ForEach(Array(PowerSeries.allCases.enumerated()), id: \.element) { i, s in
                pick(s).pinned(right - 12 - Double(2 - i) * Blade.touch, g.power - 2, .center)
            }
            AmpsChart(log: model.power, series: series, frame: g.chart, accent: accent,
                      isLive: model.hasRecentPower && !model.road.isOpen, clock: model.clock, scrubbed: $scrubbed)
            if isUnwritten {
                notWritten.environment(\.wordsWrap, true).background(Blade.veil)
                    .pinned(Blade.margin, ScreenGrid.notWritten(g.chart, scale: scale), width: right - Blade.margin)
                    .allowsHitTesting(false)
            }
            share.pinned((g.chart.x0 + right) / 2, g.chart.y1 + 19, .center)
            Entry(label: "Energy, estimate", value: energy).pinned(Blade.margin, g.energy, width: right - Blade.margin)
                .allowsHitTesting(false)
            Entry(label: rangeLabel, value: range).pinned(Blade.margin, g.range, width: right - Blade.margin)
                .allowsHitTesting(false)
            Words(note, Blade.Size.note).lineLimit(1).minimumScaleFactor(0.9)
                .pinned(Blade.margin, g.estimateNote, width: right - Blade.margin)
                .allowsHitTesting(false)
        }
    }

    private func big(_ size: Double, width: Double) -> some View {
        Group {
            if let reading {
                let text = series.text(reading)
                if text.contains(" ") {
                    phrase(text, Blade.ink)
                } else {
                    // Watts have four digits, and the letters stand beside them.
                    RollingNumber(text: text, size: min(size, TextFit.size(slots: TextFit.slots(text, atLeast: 3.6),
                                                                           width: width, height: 1000)))
                }
            } else {
                phrase("no reading", Blade.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(reading.map(series.full) ?? "no reading")
        .allowsHitTesting(false)
    }

    /// "no reading" and "under 0.3 A" are lower than a number, so their caption comes down to them.
    private var isPhrase: Bool { reading.map { series.text($0).contains(" ") } ?? true }

    private func phrase(_ text: String, _ color: Color) -> some View {
        Text(text).font(Blade.font(Blade.Size.phrase, .medium)).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.5)
    }

    private func pick(_ s: PowerSeries) -> some View {
        Button {
            series = s
            Feel.click()
        } label: {
            Text(s.unit).font(Blade.font(Blade.Size.series, s == series ? .semiBold : .regular))
                .foregroundStyle(s == series ? accent : Blade.muted)
                .overlay(alignment: .centerFirstTextBaseline) {
                    if s == series { accent.frame(width: 17, height: 2).alignmentGuide(.firstTextBaseline) { $0[.top] - 6 } }
                }
        }
        .buttonStyle(EngravedStyle(alignment: .center))
        .accessibilityLabel("Show \(s.rawValue)")
        .accessibilityAddTraits(s == series ? .isSelected : [])
    }

    // MARK: - In one column

    private var stacked: some View {
        Column(layout: layout, end: end) {
            Words(caption, Blade.Size.row)
            big(Blade.Size.columnNumber, width: layout.rulerX - Blade.margin - 12)
            HStack(spacing: 18) { ForEach(PowerSeries.allCases, id: \.self) { pick($0) } }
            GeometryReader { space in
                AmpsChart(log: model.power, series: series,
                          frame: ChartFrame(x0: 0, y0: 20 * scale, x1: space.size.width, y1: space.size.height - 22 * scale),
                          accent: accent,
                          isLive: model.hasRecentPower && !model.road.isOpen, clock: model.clock, scrubbed: $scrubbed)
            }
            .frame(height: 150 + 42 * scale)
            share
            if isUnwritten { notWritten }
            Entry(label: "Energy, estimate", value: energy)
            Entry(label: rangeLabel, value: range)
            Words(note, Blade.Size.note)
            apart
        }
    }

    // MARK: - What it says

    private var caption: String {
        guard let s = scrubbed else { return series.label }
        return "\(series.label), \(max(0, Int((model.clock() - s.t).rounded()))) s ago"
    }

    private var isKnown: Bool { model.whPerMileForCurrentMode != nil }
    private var energy: String {
        model.whPerMileForCurrentMode.map { "\(fmt(unit.energy(whPerMile: $0), 1)) \(unit.energyLabel)" } ?? "no data yet"
    }
    private var rangeLabel: String {
        "Range" + (model.currentAssist.map { " in \(assistLabel($0))" } ?? "") + ", estimate"
    }
    private var range: String {
        model.estimatedRangeMiles.map { "\(fmt(unit.distance(miles: $0), 0)) \(unit.distanceLabel)" }
            ?? (isKnown ? "no reading" : "no data yet")
    }
    private var note: String {
        isKnown ? "1 % is about 8.5 Wh, from battery % over GPS distance." : "Needs a 2 % drop and 0.5 mi. 1 % is about 8.5 Wh."
    }

    // MARK: - CSV

    private var notWritten: some View { Words(RideSamples.notWritten, Blade.Size.caption, .medium, Blade.ink) }

    private var share: some View {
        Button {
            let now = model.clock()
            let samples = model.power.runs(from: now - PowerLog.keep, to: now).flatMap { $0 }
            shared = SharedFile(csv: RideSamples(tripID: UUID(), samples: samples).csv(), name: "RX-battery-readings.csv")
            isUnwritten = shared == nil
            if isUnwritten { UIAccessibility.post(notification: .announcement, argument: RideSamples.notWritten) }
        } label: {
            Words("Share CSV", Blade.Size.caption, .medium, Blade.ink)
        }
        .buttonStyle(EngravedStyle(alignment: column ? .leading : .center))
        .disabled(!model.hasRecentPower)
        .accessibilityHint("Shares the last 90 seconds of battery readings")
    }
}
