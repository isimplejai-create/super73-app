import SwiftUI
import UIKit

/// One ride from the list: its path on the map, its numbers, and its battery amps from the start to the end. A finger along the
/// amps moves a dot along the path. A ride without a path says why, and has everything else.
struct RidePage: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.wordScale) private var scale
    let id: UUID?
    let accent: Color
    let onBack: () -> Void
    @AppStorage(RoadKeys.satellite) private var isSatellite = false

    /// Nil until its two files have been read.
    @State private var past: PastRide?
    /// In place of the map.
    @State private var note: String?
    @State private var moment: PastRide.Moment?
    @State private var isTouched = false
    @State private var isPlain = false
    @State private var shared: SharedFile?
    @State private var isUnwritten = false

    private var ride: Trip? { model.shownTrips.first { $0.id == id } }
    private var unit: SpeedUnit { model.settings.unit }
    /// Very large text gets a part that scrolls. The map and the chart keep their size.
    private var isColumn: Bool { TextFit.needsColumn(scale: scale) }

    var body: some View {
        GeometryReader { space in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    BackButton(text: "Rides", onBack: onBack)
                    Spacer(minLength: 0)
                    if past?.hasPath == true {
                        Pick(text: "Map", isPicked: !isSatellite, accent: accent) { isSatellite = false }
                        Pick(text: "Satellite", isPicked: isSatellite, accent: accent) { isSatellite = true }
                    }
                }
                .environment(\.wordScale, min(scale, 1.6))
                .padding(.horizontal, Blade.margin)
                if let ride, let past {
                    if isColumn { column(ride, past, Double(space.size.height)) } else { placed(ride, past, isTall: space.size.height > 700) }
                }
            }
        }
        .background(Color.black.ignoresSafeArea().onTapGesture {})
        .task(id: id) { await load() }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .onChange(of: model.road.isOpen) { _, isOpen in if isOpen { shared = nil } }
        .accessibilityAction(.escape, onBack)
    }

    private func load() async {
        guard let ride else { return onBack() }
        let hasPath = model.ridesWithPath.contains(ride.id)
        let samples = model.ridesWithPower.contains(ride.id) ? await model.recorder.load(ride.id) : nil
        let path = hasPath ? await model.recorder.loadPath(ride.id) : nil
        // Hours of points: not on the thread that draws.
        let isCut = model.selfEnded.contains(ride.id)
        let read = await Task.detached { PastRide(ride, samples: samples?.samples ?? [], path: path, endedByItself: isCut) }.value
        note = RidePath.note(hasFile: hasPath, path: path, start: ride.start, since: model.pathsSince)
        past = read
        #if targetEnvironment(simulator)
        if let t = MapProof.finger { moment = read.moment(at: t) }
        #endif
    }

    // MARK: Where everything is

    private func placed(_ ride: Trip, _ past: PastRide, isTall: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(ride).padding(.horizontal, Blade.margin).padding(.bottom, 6)
            ground(past).frame(maxHeight: past.hasPath ? .infinity : 96)
            if past.hasPath { AmpLegend().frame(height: 26) }
            readout(past).padding(.horizontal, Blade.margin).padding(.top, isTall ? 16 : 8)
            chart(past).frame(maxHeight: past.hasPath ? (isTall ? 128 : 96) : 200)
            numbers(ride).padding(.horizontal, Blade.margin).padding(.top, isTall ? 14 : 6)
            actions(ride, past).padding(.horizontal, Blade.margin).padding(.top, isTall ? 8 : 0)
            if !past.hasPath { Spacer(minLength: 0) }
        }
        .padding(.bottom, 6)
    }

    private func column(_ ride: Trip, _ past: PastRide, _ height: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if past.hasPath {
                ground(past).frame(height: height * 0.32)
                AmpLegend().frame(height: 26)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    title(ride)
                    if !past.hasPath, let note { Words(note, Blade.Size.place, .medium, Blade.ink) }
                    readout(past)
                    chart(past).frame(height: 110 + 22 * scale).padding(.horizontal, -Blade.margin)
                    ForEach(cells(ride), id: \.label) { Entry(label: $0.label, value: $0.value) }
                    small(ride)
                    actions(ride, past)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Blade.margin)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.visible)
            .modifier(SinkingEdge())
            .environment(\.wordsWrap, true)
        }
    }

    private func title(_ ride: Trip) -> some View {
        Words(ride.start.formatted(date: .abbreviated, time: .shortened), Blade.Size.row, .medium, Blade.ink).accessibilityAddTraits(.isHeader)
    }

    // MARK: The map

    private func ground(_ past: PastRide) -> some View {
        ZStack(alignment: .top) {
            if past.hasPath {
                RideMap(runs: past.runs, start: past.start, end: past.end, top: past.top, dot: moment?.spot, isSatellite: isSatellite,
                        onPlain: { isPlain = $0 })
                    .accessibilityLabel("Map of the ride")
                if isPlain {
                    Words(RoadWords.noSignalPast, Blade.Size.caption, .medium, Blade.white)
                        .padding(.horizontal, Blade.margin).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).background(.black)
                }
            } else if let note {
                Words(note, Blade.Size.place, .medium, Blade.ink)
                    .padding(.horizontal, Blade.margin).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .environment(\.wordsWrap, true)
        .environment(\.wordScale, min(scale, 1.6))
        .overlay(alignment: .top) { Blade.line.frame(height: 1) }
        .overlay(alignment: .bottom) { Blade.line.frame(height: 1) }
    }

    // MARK: The amps

    /// What the chart is, or what was at the moment under the finger.
    @ViewBuilder
    private func readout(_ past: PastRide) -> some View {
        if let m = moment {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Words(rideTime(m.t), Blade.Size.value, .medium, Blade.white)
                Words(m.reading.map(PowerSeries.amps.full) ?? "no amps reading", m.reading == nil ? Blade.Size.row : Blade.Size.value, .medium, Blade.white)
                if past.hasPath {
                    if m.spot == nil {
                        Words("no position", Blade.Size.row, .medium, Blade.sun)
                    } else if let mps = m.mps {
                        Words("\(fmt(unit.speed(kmh: Units.mpsToKmh(mps)), 0)) \(unit.label)", Blade.Size.value, .medium, Blade.white)
                    }
                }
            }
            .environment(\.wordsWrap, false)
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(height: 30 * min(scale, 1.4), alignment: .bottomLeading)
        } else {
            Words(past.hasReadings ? "Battery amps, whole ride" : "No amps for this ride.", Blade.Size.row)
                .environment(\.wordsWrap, false)
                .frame(height: 30 * min(scale, 1.4), alignment: .bottomLeading)
        }
    }

    @ViewBuilder
    private func chart(_ past: PastRide) -> some View {
        if past.hasReadings || past.hasPath {
            RideAmps(past: past, moment: $moment, isTouched: $isTouched)
                .task(id: isTouched) {
                    // The finger is gone: the dot stays for a moment, long enough to look up.
                    guard !isTouched, moment != nil else { return }
                    #if targetEnvironment(simulator)
                    if MapProof.finger != nil { return }
                    #endif
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled { moment = nil }
                }
        }
    }

    // MARK: Its numbers

    private func cells(_ ride: Trip) -> [(label: String, value: String)] {
        [("Distance, GPS", "\(fmt(unit.distance(meters: ride.meters), 2)) \(unit.distanceLabel)"), ("Time", durationText(ride.duration)),
         ("Top speed", ride.topSpeed(unit).map { "\(fmt($0, 0)) \(unit.label)" } ?? "none"), ("Battery", ride.batteryText ?? "no reading")]
    }

    private func numbers(_ ride: Trip) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ForEach(Array(cells(ride).enumerated()), id: \.offset) { i, cell in
                    if i > 0 { Spacer(minLength: 0) }
                    // The font's own lines are far apart.
                    VStack(alignment: .leading, spacing: -4) {
                        Words(cell.label, PastRide.captionSize)
                        Words(cell.value, PastRide.valueSize, .medium, Blade.ink)
                    }
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
            }
            small(ride)
        }
    }

    private func small(_ ride: Trip) -> some View {
        Words([ride.mainAssist.map { "Mostly level \(assistLabel($0))." }, "Battery from the display, unverified."].compactMap { $0 }.joined(separator: " "),
              Blade.Size.note)
    }

    private func actions(_ ride: Trip, _ past: PastRide) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Acts {
                if past.hasReadings { Act("Share amps, CSV") { share(ride) } }
                Act("Delete") {
                    Feel.click()
                    withAnimation(Blade.Motion.shift) { model.deleteTrip(ride.id) }
                    UIAccessibility.post(notification: .announcement, argument: "Ride deleted. Undo is below the list.")
                    // "Undo" is under the list.
                    onBack()
                }
            }
            if isUnwritten { Words(RideSamples.notWritten, Blade.Size.caption, .medium, Blade.ink) }
        }
    }

    /// The file as it is, with everything that was recorded.
    private func share(_ ride: Trip) {
        Task {
            guard let samples = await model.recorder.load(ride.id) else { return }
            shared = SharedFile(csv: samples.csv(), name: ride.csvName())
            isUnwritten = shared == nil
            if isUnwritten { UIAccessibility.post(notification: .announcement, argument: RideSamples.notWritten) }
        }
    }
}

/// Battery amps of the whole ride: thin bars in the colours of the path. A finger on them is a moment of the ride.
private struct RideAmps: View {
    @Environment(\.wordScale) private var scale
    let past: PastRide
    @Binding var moment: PastRide.Moment?
    @Binding var isTouched: Bool
    @State private var pace = TickPace()

    private var foot: Double { 20 * min(scale, 1.6) }

    var body: some View {
        GeometryReader { space in
            let wide = max(1, Double(space.size.width) - 2 * Blade.margin), high = max(1, Double(space.size.height) - foot - 8)
            let chart = RideChart(past.samples, seconds: past.seconds, width: wide)
            ZStack {
                Canvas { canvas, _ in draw(&canvas, chart, high) }.allowsHitTesting(false)
                TouchPad { touch in
                    switch touch {
                    case let .down(x), let .moved(x):
                        isTouched = true
                        let new = past.moment(at: chart.time(atX: x - Blade.margin))
                        guard new != moment else { return }
                        // One tick for each new reading, and not hundreds in a flick over an hour of them.
                        if new.reading != moment?.reading && pace.heard(at: RideClock.now) { Feel.point() }
                        moment = new
                    case .up, .taken: isTouched = false
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery amps of the whole ride, chart")
                .accessibilityValue(moment.map(spoken) ?? chart.peak.map { "Highest \(PowerSeries.amps.full($0)) after \(rideTime($0.t))" } ?? "No amps for this ride.")
                .accessibilityAdjustableAction { direction in
                    let step = past.seconds / 20
                    moment = past.moment(at: (moment?.t ?? 0) + (direction == .increment ? step : -step))
                }
            }
        }
    }

    private func spoken(_ m: PastRide.Moment) -> String {
        "\(rideTime(m.t)), \(m.reading.map(PowerSeries.amps.full) ?? "no amps reading")" + (past.hasPath && m.spot == nil ? ", no position" : "")
    }

    private func draw(_ canvas: inout GraphicsContext, _ chart: RideChart, _ high: Double) {
        let x0 = Blade.margin, y1 = high + 8
        func y(_ amps: Double) -> Double { y1 - min(1, amps / RideChart.most) * high }
        for bar in chart.bars {
            // No current at all still leaves a mark: something was read.
            let top = min(y(bar.amps), y1 - 1.5)
            canvas.fill(Path(CGRect(x: x0 + bar.x - 0.7, y: top, width: 1.4, height: y1 - top)), with: .color(Color(BladeInk.band(bar.band))))
        }
        if past.hasReadings {
            let limit = y(50)
            canvas.stroke(line(x0, limit, x0 + chart.width, limit), with: .color(Blade.measure), style: StrokeStyle(lineWidth: 1, dash: [7, 4]))
        }
        canvas.stroke(line(x0, y1 + 0.5, x0 + chart.width, y1 + 0.5), with: .color(Blade.line), lineWidth: 1)
        let size = Blade.Size.note * min(scale, 1.6)
        func words(_ text: String, _ x: Double, _ y: Double, _ anchor: UnitPoint, _ color: Color = Blade.muted) {
            canvas.draw(Text(text).font(Blade.font(size, .medium)).foregroundStyle(color), at: CGPoint(x: x, y: y), anchor: anchor)
        }
        words("0:00", x0, y1 + 1 + foot / 2, .leading)
        words(rideTime(past.seconds), x0 + chart.width, y1 + 1 + foot / 2, .trailing)
        if let peak = chart.peak, moment == nil {
            // Beside the limit's name, never over it.
            let limit = "50 A limit", text = "Peak \(PowerSeries.amps.full(peak))", half = Blade.width(text, size, .medium) / 2
            let right = x0 + chart.width - Blade.width(limit, size, .medium) - 10 - half
            words(limit, x0 + chart.width, y(50) - size * 0.6, .trailing)
            words(text, min(max(x0 + chart.x(at: peak.t), x0 + half), max(x0 + half, right)), max(y1 - high - 2, y(peak.amps) - size * 0.6), .center, Blade.ink)
        }
        if let m = moment {
            let x = x0 + chart.x(at: m.t)
            canvas.stroke(line(x, 0, x, y1), with: .color(Blade.white), lineWidth: 1.5)
            if let r = m.reading {
                let dot = Path(ellipseIn: CGRect(x: x - 5, y: y(max(0, r.amps)) - 5, width: 10, height: 10))
                canvas.fill(dot, with: .color(Blade.white))
                canvas.stroke(dot, with: .color(.black), lineWidth: 1.5)
            }
        }
    }
}
