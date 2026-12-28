import SwiftUI
import UIKit

/// The riding page: speed, level, battery and amps, the map with the bike on it, and the amp limit. All of it stays while the
/// bike moves. It comes by itself above 3 mph, and by one tap on "Map". When it shows and what it offers is in RoadPageRule,
/// where everything stands in RoadGrid.
struct RoadPage: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.wordScale) private var scale
    @Environment(\.drawLimit) private var limit
    @Environment(\.openURL) private var openURL
    @ObservedObject var way: RoadWay
    let accent: Color
    /// The same on the next start.
    @AppStorage(RoadKeys.satellite) private var isSatellite = false

    @State private var touches = RoadTouches()
    @State private var follows = true
    @State private var isPlain = false
    /// Of the words over the map.
    @State private var noteHeight = 0.0
    /// How often somebody wanted to see the bike again.
    @State private var centers = 0

    private var unit: SpeedUnit { model.settings.unit }
    private var level: Int? { model.currentAssist }
    private var isLocationOff: Bool { model.locationStatus == .denied || model.locationStatus == .restricted }

    var body: some View {
        ZStack {
            whole
                // The keyboard of the search must not squeeze it.
                .ignoresSafeArea(.keyboard)
                .accessibilityHidden(way.pick.shown == .search)
            if way.pick.shown == .search { SearchPage(way: way, from: model.position?.spot, isMetric: unit == .kmh).transition(.opacity) }
        }
        .animation(Blade.Motion.swap, value: way.pick)
        .background(Color.black.ignoresSafeArea())
    }

    private var whole: some View {
        GeometryReader { space in
            let safe = space.safeAreaInsets
            page(BladeLayout(width: space.size.width, height: space.size.height + safe.top + safe.bottom,
                             top: safe.top, bottom: safe.bottom))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        }
    }

    private func page(_ layout: BladeLayout) -> some View {
        // On a small phone the whole route needs the room of the next turn, while somebody who stands looks at it.
        let turn = hasSheet && !layout.isTall ? nil : model.guide?.turn
        let g = RoadGrid(layout, hasTurn: turn != nil, hasLegend: !model.path.runs.isEmpty && !isLocationOff && model.position != nil)
        return ZStack {
            // Whatever lies between the parts takes the touch and does nothing with it: the bike is under this page.
            Color.black.contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true)
            ground(g)
            if let turn, let area = g.turn { TurnBand(turn: turn, isMetric: unit == .kmh).filling(area) }
            if let area = g.legend { AmpLegend().filling(area) }
            numbers(g)
            LimitSlider(grid: g, state: AmpLimit.state(version: model.controllerVersionRaw.map(Int.init), isAssistActive: model.wheelieSnap.mode.isActive),
                        value: nil, amps: model.reading.map(PowerSeries.amps.full), accent: accent,
                        onTouch: { touch(.limit, $0) },
                        // Part 3 sends it from here. Until then the slider is grey and never says anything.
                        onSet: { _ in })
                .accessibilityHidden(hasSheet)
            if hasSheet { PlaceSheet(way: way, grid: g, from: model.position?.spot, isMetric: unit == .kmh, accent: accent, onClear: clear).transition(.opacity) }
            row(g)
        }
    }

    /// A picked place, or the destination, in the part of the slider. Only while standing: `RoadPick` takes it away.
    private var hasSheet: Bool { way.pick.spot != nil || way.pick.shown == .route }

    /// The bike again, because there is no place to look at any more. A picked spot goes before the destination does.
    private func clear() {
        if way.pick.spot != nil { way.putAway() } else { way.clear() }
        centers += 1
    }

    private func touch(_ zone: RoadTouches.Zone, _ isDown: Bool) {
        let was = touches.isHold
        touches.set(zone, isDown: isDown)
        if touches.isHold != was { model.touchRiding(isDown: touches.isHold) }
    }

    // MARK: The row at the top

    @ViewBuilder
    private func row(_ g: RoadGrid) -> some View {
        let words = min(scale, TextFit.mostPlaced)
        if model.road.showsBack {
            Button {
                Feel.tap()
                model.leaveRoad()
            } label: {
                HStack(spacing: 8) {
                    Pointer().fill(Blade.white).frame(width: 9, height: 12).rotationEffect(.degrees(180))
                    Text("Back to the bike").font(Blade.font(Blade.Size.action * words, .medium)).foregroundStyle(Blade.white).fixedSize()
                }
                .padding(.leading, Blade.margin)
                .frame(width: g.back.width, height: g.back.height, alignment: .leading)
            }
            .buttonStyle(EngravedStyle())
            .filling(g.back)
            // One switch: how the ground looks.
            HStack(spacing: 24) {
                Pick(text: "Map", isPicked: !isSatellite, accent: accent) { isSatellite = false }
                Pick(text: "Satellite", isPicked: isSatellite, accent: accent) { isSatellite = true }
            }
            .environment(\.wordScale, words)
            .padding(.trailing, Blade.margin)
            .filling(g.look, alignment: .trailing)
        } else if model.isRidingTouched {
            Text(RideWatch.holdWords).font(Blade.font(Blade.Size.roadHold * min(scale, RoadGrid.mostNote), .medium)).foregroundStyle(Blade.white)
                .pinned(g.map.width / 2, g.rowLine, .center)
                .allowsHitTesting(false)
        } else if let words = way.shown.missing ?? way.shown.kind?.words {
            Text(words).font(Blade.font(Blade.Size.roadHold * min(scale, RoadGrid.mostNote), .medium)).foregroundStyle(Blade.sun)
                .pinned(Blade.margin, g.rowLine)
                .allowsHitTesting(false)
        }
    }

    // MARK: The numbers

    private func numbers(_ g: RoadGrid) -> some View {
        ZStack {
            if let speed {
                // The last digit keeps its place, so 9 and 10 do not jump.
                RollingNumber(text: speed, size: g.speedSize(slots: TextFit.slots(speed, atLeast: 2)), weight: .semiBold, color: Blade.white, rolls: false)
                    .pinned(g.column - RoadGrid.gap, g.speed, .trailing)
            } else {
                Text("no reading").font(Blade.font(Blade.Size.phrase, .medium)).foregroundStyle(Blade.sun)
                    .pinned(Blade.margin, g.speed - 48)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if model.speed?.source == .display {
                    Text("display, unverified").font(Blade.font(Blade.Size.roadNote, .medium)).foregroundStyle(Blade.sun)
                }
                Text(unit.label).font(Blade.font(Blade.Size.roadUnit, .medium)).foregroundStyle(Blade.white)
            }
            // Under the last digit, which is always there.
            .pinned(g.column - RoadGrid.gap - 4, g.unit, .trailing)
            value(0, level == nil ? "Level, no reading" : "Level", level.map(assistLabel), level.map(Blade.accent) ?? Blade.white, g)
            value(1, model.liveBatteryPct == nil ? "Battery, no reading" : "Battery, unverified", model.liveBatteryPct.map { "\($0)%" }, Blade.white, g)
            value(2, model.reading == nil ? "Amps, no reading" : "Battery amps", model.reading.map(PowerSeries.amps.full), Blade.white, g)
            ForEach(0..<2, id: \.self) { i in
                Blade.rule.frame(height: 1).padding(.leading, g.column).padding(.trailing, Blade.margin)
                    .position(x: g.map.width / 2, y: g.rule(i))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // The only place where holding counts, and only while riding. The model asks for that.
        .overlay {
            TouchPad { touch in
                switch touch {
                case .down: self.touch(.numbers, true)
                case .moved: break
                case .up, .taken: self.touch(.numbers, false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Riding")
            .accessibilityValue(spoken)
            .accessibilityAction(named: "Back to the bike") { model.leaveRoad() }
            .filling(g.numbers)
        }
    }

    private func value(_ i: Int, _ caption: String, _ text: String?, _ color: Color, _ g: RoadGrid) -> some View {
        let words = NumberWords(text ?? "--")
        let before = words.before.map { Blade.width($0, Blade.Size.roadBefore, .semiBold) + RoadGrid.beforeGap } ?? 0
        let size = g.valueSize(number: Blade.width(words.number, 100, .semiBold) / 100, before: before)
        return ZStack {
            Text(caption).font(Blade.font(Blade.Size.roadCaption * min(scale, TextFit.mostPlaced), .medium)).foregroundStyle(Blade.sun)
                .pinned(g.column, g.caption(i))
            HStack(alignment: .firstTextBaseline, spacing: RoadGrid.beforeGap) {
                if let before = words.before { Text(before).font(Blade.font(Blade.Size.roadBefore, .semiBold)) }
                Text(words.number).font(Blade.font(size, .semiBold))
            }
            .foregroundStyle(text == nil ? Blade.sun : color)
            .pinned(g.column, g.value(i))
        }
    }

    private var speed: String? { model.speed.map { String(Int(unit.speed(kmh: $0.kmh).rounded())) } }
    private var spoken: String {
        let source = model.speed?.source == .display ? "\(unit.label), from the display, unverified" : unit.label
        return "\(speed.map { "\($0) \(source)" } ?? "No speed reading"), level \(level.map(assistLabel) ?? "not read"), "
            + "battery \(model.liveBatteryPct.map { "\($0) percent, unverified" } ?? "not read"), "
            + (model.reading.map(PowerSeries.amps.full) ?? "no amps reading")
    }

    // MARK: The map

    @ViewBuilder
    private func ground(_ g: RoadGrid) -> some View {
        ZStack {
            if isLocationOff {
                VStack(alignment: .leading, spacing: 4) {
                    Words(RoadWords.off, Blade.Size.action, .medium, Blade.white)
                    Act("Open iOS Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                .environment(\.wordScale, min(scale, 1.6))
                .environment(\.wordsWrap, true)
                .padding(.horizontal, Blade.margin)
                .filling(g.map, alignment: .leading)
            } else if let fix = model.position {
                BikeMap(fix: fix, isOld: model.isPositionOld, isMoving: !model.road.isParked, runs: model.path.runs, route: model.guide?.line ?? [],
                        pin: way.pick.spot?.spot ?? way.shown.destination?.spot, looks: way.looks, covered: noteTexts.isEmpty ? 0 : noteHeight,
                        isSatellite: isSatellite, accent: Blade.accentInk(level ?? 0), centers: centers,
                        glides: limit.tilts && !Blade.Motion.isReduced, compass: model.compass, clock: model.clock,
                        onFollow: { follows = $0 }, onPlain: { isPlain = $0 }, onTouch: { touch(.map, $0) }, onHold: held)
                    .accessibilityLabel("Map")
                    .filling(g.map)
                notes.filling(g.map, alignment: .top)
                if !follows { center.filling(g.center) }
                if model.road.isParked && !hasSheet { look.filling(g.search) }
            } else {
                Words(RoadWords.waiting, Blade.Size.action, .medium, Blade.sun).environment(\.wordScale, min(scale, 1.6)).filling(g.map)
            }
            ForEach([g.map.top, g.map.bottom], id: \.self) { y in
                Blade.line.frame(height: 1).position(x: g.map.width / 2, y: y).allowsHitTesting(false)
            }
        }
    }

    private var noteTexts: [String] {
        [isPlain ? RoadWords.noSignal : nil, model.isPositionOld ? RoadWords.old : nil, way.shown.showsAdvice ? WayThere.advice : nil].compactMap { $0 }
    }

    /// Along the top, because Apple's logo and the Legal link have the bottom.
    @ViewBuilder
    private var notes: some View {
        let texts = noteTexts
        if !texts.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(texts, id: \.self) { Words($0, Blade.Size.roadNote, .medium, Blade.white) }
            }
            .environment(\.wordScale, min(scale, RoadGrid.mostNote))
            .environment(\.wordsWrap, true)
            .padding(.horizontal, Blade.margin)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black)
            .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { noteHeight = $0 }
            .allowsHitTesting(false)
        }
    }

    /// Half a second on the map, with nothing else touched.
    private func held(_ spot: Spot) {
        guard model.road.isParked, touches.isMapAlone, spot.isValid else { return }
        Feel.click()
        way.choose(Destination(spot: spot), isInSight: true)
    }

    /// To look for a place, or to see the route that is set.
    private var look: some View {
        let isSet = way.shown.destination != nil
        return Button {
            Feel.tap()
            if isSet { way.showRoute() } else { way.openSearch() }
        } label: {
            HStack(spacing: 7) {
                if !isSet { Glass().stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .square)).frame(width: 15, height: 15) }
                Text(isSet ? "Route" : "Search").font(Blade.font(Blade.Size.action * min(scale, TextFit.mostPlaced), .medium)).foregroundStyle(Blade.white).fixedSize()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { CutPlate().fill(.black) }
            .overlay { CutPlate().stroke(Blade.line, lineWidth: 1) }
        }
        .buttonStyle(EngravedStyle(alignment: .center))
        .accessibilityLabel(isSet ? "The route" : "Search for a place")
    }

    private var center: some View {
        Button {
            Feel.tap()
            centers += 1
        } label: {
            VStack(spacing: 0) {
                BladeMark().fill(accent).frame(width: 18, height: 21)
                Text("Center").font(Blade.font(Blade.Size.note, .medium)).foregroundStyle(Blade.white).fixedSize()
            }
            .frame(width: 56, height: 56)
            .background { CutPlate().fill(.black) }
            .overlay { CutPlate().stroke(Blade.line, lineWidth: 1) }
        }
        .buttonStyle(EngravedStyle(alignment: .center))
        .accessibilityLabel("Center the map on the bike")
    }
}

/// What the page remembers from one start to the next.
enum RoadKeys { static let satellite = "map.satellite" }

/// A looking glass.
private struct Glass: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            let d = r.width * 0.7
            p.addEllipse(in: CGRect(x: r.minX, y: r.minY, width: d, height: d))
            p.move(to: CGPoint(x: r.minX + d * 0.87, y: r.minY + d * 0.87))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        }
    }
}

/// The bike's mark on the map, for a button.
private struct BladeMark: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY - r.height * 0.2),
                        CGPoint(x: r.minX, y: r.maxY)])
            p.closeSubpath()
        }
    }
}

// MARK: - The next turn

/// Black over the map: which way, how far, and where. One line that is read while riding.
private struct TurnBand: View {
    let turn: NextTurn
    let isMetric: Bool

    var body: some View {
        HStack(spacing: 12) {
            TurnArrow(way: turn.way).stroke(Blade.white, style: StrokeStyle(lineWidth: 6, lineJoin: .miter)).frame(width: 40, height: 40)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                if let meters = turn.meters {
                    Text(NextTurn.distance(meters, isMetric: isMetric)).font(Blade.font(Blade.Size.turnFar, .semiBold)).foregroundStyle(Blade.white).fixedSize()
                }
                // A name that is too long is cut at its end. It never gets smaller than 26 points.
                Text(turn.words).font(Blade.font(Blade.Size.turnWords, .semiBold)).foregroundStyle(Blade.white).lineLimit(1)
                    .minimumScaleFactor(26 / Blade.Size.turnWords)
            }
            // The font's own lines are higher than the band.
            .frame(height: 40)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Blade.margin)
        .frame(maxHeight: .infinity)
        .background(.black)
        .overlay(alignment: .top) { Blade.line.frame(height: 1) }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(turn.spoken(isMetric: isMetric))
    }
}

/// Drawn from the angle of the turn: a shaft up to the bend, and an arrow out of it.
private struct TurnArrow: Shape {
    let way: TurnWay

    func path(in r: CGRect) -> Path {
        Path { p in
            let s = Double(r.width), left = Double(r.minX), top = Double(r.minY)
            func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: left + x * s, y: top + y * s) }
            /// An open arrow head with its tip at `x`, `y`.
            func head(_ x: Double, _ y: Double, _ degrees: Double) {
                func back(_ side: Double) -> CGPoint {
                    let b: Double = degrees * .pi / 180 + .pi + side
                    return at(x + 0.30 * sin(b), y - 0.30 * cos(b))
                }
                p.move(to: back(-0.72))
                p.addLine(to: at(x, y))
                p.addLine(to: back(0.72))
            }
            switch way {
            case .arrive:
                p.addEllipse(in: r.insetBy(dx: 0.14 * s, dy: 0.14 * s))
                p.addEllipse(in: r.insetBy(dx: 0.42 * s, dy: 0.42 * s))
            case .off:
                // Beside the line, and not on it.
                p.move(to: at(0.24, 0.02))
                p.addLine(to: at(0.24, 0.98))
                p.addEllipse(in: CGRect(x: left + 0.52 * s, y: top + 0.32 * s, width: 0.36 * s, height: 0.36 * s))
            case .back:
                p.move(to: at(0.74, 0.96))
                p.addLine(to: at(0.74, 0.20))
                p.addLine(to: at(0.26, 0.20))
                p.addLine(to: at(0.26, 0.80))
                head(0.26, 0.84, 180)
            default:
                let degrees: Double
                switch way {
                case .slightLeft: degrees = -45
                case .slightRight: degrees = 45
                case .left: degrees = -90
                case .right: degrees = 90
                case .sharpLeft: degrees = -135
                case .sharpRight: degrees = 135
                default: degrees = 0
                }
                let a: Double = degrees * .pi / 180, side: Double = sin(a)
                // The shaft stands on the other side of the way out, so the arrow has the width.
                let x = 0.5 - 0.26 * side, bend = degrees == 0 ? 0.5 : abs(degrees) > 100 ? 0.22 : 0.42
                let long = degrees == 0 ? 0.44 : abs(degrees) == 90 ? 0.62 : 0.56
                let tipX = x + long * sin(a), tipY = bend - long * cos(a)
                p.move(to: at(x, 0.98))
                p.addLine(to: at(x, bend))
                p.addLine(to: at(tipX, tipY))
                head(tipX, tipY, degrees)
            }
        }
    }
}

// MARK: - The colours of the path

/// Five steps of battery amps, as a scale, and grey for no reading. It stands under the map and not on it.
struct AmpLegend: View {
    private static let bar = 5.0

    var body: some View {
        Canvas { canvas, size in
            let left = Blade.margin, grey = 58.0, gap = 14.0, heat = AmpBand.allCases.filter { $0 != .none }
            let wide = (size.width - 2 * left - grey - gap) / Double(heat.count)
            func text(_ s: String, _ x: Double) {
                canvas.draw(Text(s).font(Blade.font(Blade.Size.note, .medium)).foregroundStyle(Blade.sun), at: CGPoint(x: x, y: 17), anchor: .center)
            }
            for (i, band) in heat.enumerated() {
                canvas.fill(Path(CGRect(x: left + Double(i) * wide, y: 4, width: wide - 1, height: Self.bar)), with: .color(Color(BladeInk.band(band))))
            }
            // The numbers stand where one colour ends and the next begins.
            for (i, amps) in ["5", "15", "25", "40 A"].enumerated() { text(amps, left + Double(i + 1) * wide) }
            let x = size.width - left - grey
            canvas.fill(Path(CGRect(x: x, y: 4, width: grey, height: Self.bar)), with: .color(Color(BladeInk.band(.none))))
            text(AmpBand.none.words, x + grey / 2)
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel("Colours of the path")
        .accessibilityValue(AmpBand.allCases.map(\.words).joined(separator: ", "))
    }
}
