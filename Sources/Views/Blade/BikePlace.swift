import SwiftUI
import UIKit

/// The whole bike: speed beside the front wheel, amps beside the motor, and battery, lights and the ride under it.
struct BikePlace: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @Environment(\.wordScale) private var scale
    @ObservedObject var pit: Cockpit
    let layout: BladeLayout
    let accent: Color
    let column: Bool
    let end: ColumnEnd
    let apart: ApartButton
    let onChoose: () -> Void

    private var unit: SpeedUnit { model.settings.unit }
    private var asksForLink: Bool { !model.phase.isReady || pit.showsLink }
    private var isLocationOff: Bool { model.locationStatus == .denied || model.locationStatus == .restricted }

    var body: some View {
        if column { stacked } else { placed(grid) }
    }

    // MARK: - Around the bike

    private func placed(_ g: ScreenGrid) -> some View {
        let edge = layout.width - Blade.margin
        return ZStack {
            linkLine.pinned(Blade.margin, g.topLine)
            if asksForLink {
                Words(advice).environment(\.wordsWrap, true)
                    .background(Blade.veil.opacity(adviceLines > 1 ? 1 : 0))
                    .pinned(Blade.margin, g.advice, width: edge - Blade.margin)
                    .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(actionRows, id: \.first) { row in
                        HStack(alignment: .firstTextBaseline, spacing: Self.between) { ForEach(row, id: \.self) { button(actions[$0]) } }
                            .padding(.horizontal, 8).background(Blade.veil).padding(.horizontal, -8)
                    }
                }
                .pinned(Blade.margin, g.actions)
            }
            // With the bike apart, its parts need the room.
            if !pit.isApart {
                if g.showsSpeed { speed(g) }
                Button { pit.show(.power) } label: {
                    cellWords("Battery amps", amps, isMissing: model.reading == nil, size: Blade.Size.caption)
                }
                .buttonStyle(EngravedStyle())
                .accessibilityLabel("Battery amps")
                .accessibilityValue(amps)
                .accessibilityHint("Shows the chart")
                .pinned(Blade.margin, g.amps)
            }
            Blade.rule.frame(width: edge - Blade.margin, height: 1).position(x: layout.width / 2, y: g.rowRule)
            cellWords(batteryLabel, battery, isMissing: model.liveBatteryPct == nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(batteryLabel).accessibilityValue(battery)
                .pinned(g.columns[0], g.row)
                .allowsHitTesting(false)
            Button(action: switchLights) { cellWords("Lights", lights, isMissing: model.control == nil) }
                .buttonStyle(EngravedStyle(dims: false))
                .disabled(!canSwitchLights)
                .accessibilityLabel("Lights").accessibilityValue(lights)
                .pinned(g.columns[1], g.row)
            Button(action: startOrEnd) { cellWords(rideLabel, rideAction, isMissing: false) }
                .buttonStyle(EngravedStyle())
                .accessibilityLabel(rideAction).accessibilityValue(rideLabel)
                .pinned(g.columns[2], g.row)
        }
        .animation(Blade.Motion.shift, value: pit.showsLink)
        .animation(Blade.Motion.swap, value: pit.isApart)
    }

    @ViewBuilder
    private func speed(_ g: ScreenGrid) -> some View {
        if let mps = model.gpsSpeedMps {
            Words("GPS speed, \(unit.label)").pinned(Blade.margin, g.speedCaption).allowsHitTesting(false)
            RollingNumber(text: speedText(mps), size: g.speedSize)
                .accessibilityLabel("GPS speed").accessibilityValue("\(speedText(mps)) \(unit.label)")
                .pinned(Blade.margin - 2, g.speed)
        } else if isLocationOff {
            Button(action: openSettings) { Words(locationNote, Blade.Size.note, .medium, Blade.ink).environment(\.wordsWrap, true) }
                .buttonStyle(EngravedStyle())
                .accessibilityHint("Opens iOS Settings")
                .pinned(Blade.margin, g.speedCaption, width: layout.rulerX - 0.645 * layout.scale - 4 - Blade.margin)
        } else {
            Words("GPS speed").pinned(Blade.margin, g.speedCaption).allowsHitTesting(false)
            Words("no reading", Blade.Size.silence, .medium).pinned(Blade.margin, g.speedCaption + 32).allowsHitTesting(false)
        }
        if !asksForLink, let shown = displaySpeed {
            Group {
                Words(shown, Blade.Size.caption, .medium, Blade.ink).pinned(Blade.margin, g.display)
                Words("unverified", Blade.Size.note).pinned(Blade.margin, g.displayNote)
            }
            .allowsHitTesting(false)
        }
    }

    private func value(_ text: String, isMissing: Bool) -> some View {
        Words(text, isMissing ? Blade.Size.row : Blade.Size.value, .medium, isMissing ? Blade.muted : Blade.ink)
    }

    /// A value with its label above it. The baseline is the value's.
    private func cellWords(_ label: String, _ text: String, isMissing: Bool, size: Double = Blade.Size.cell) -> some View {
        let up = ScreenGrid(layout, asksForLink: false).cellStep
        return value(text, isMissing: isMissing)
            .overlay(alignment: .leadingFirstTextBaseline) {
                Words(label, size).fixedSize().alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + up }
            }
            .padding(.top, 14)
    }

    // MARK: - In one column

    private var stacked: some View {
        Column(layout: layout, end: end) {
            linkLine
            if asksForLink {
                Words(advice)
                ForEach(actions.indices, id: \.self) { button(actions[$0]) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Words("GPS speed, \(unit.label)")
                if let mps = model.gpsSpeedMps {
                    RollingNumber(text: speedText(mps), size: Blade.Size.columnNumber)
                } else {
                    Words("no reading", Blade.Size.silence, .medium)
                }
                if let shown = displaySpeed {
                    Words(shown, Blade.Size.caption, .medium, Blade.ink)
                    Words("unverified", Blade.Size.note)
                }
            }
            .accessibilityElement(children: .combine)
            if isLocationOff {
                Button(action: openSettings) { Words(locationNote, Blade.Size.note, .medium, Blade.ink) }
                    .buttonStyle(EngravedStyle())
            }
            Entry(label: "Battery", value: battery, note: "from the display, unverified")
            Entry(label: "Battery amps", value: amps)
            Button(action: switchLights) { Entry(label: "Lights", value: lights) }
                .buttonStyle(EngravedStyle(dims: false)).disabled(!canSwitchLights)
            Button(action: startOrEnd) {
                VStack(alignment: .leading) {
                    Words(rideAction, Blade.Size.value, .medium, Blade.ink)
                    Words(rideLabel, Blade.Size.note)
                }
            }
            .buttonStyle(EngravedStyle())
            apart
        }
    }

    // MARK: - The connection

    private var linkLine: some View {
        Button { if model.phase.isReady { pit.showsLink.toggle() } } label: {
            HStack(alignment: .firstTextBaseline, spacing: LinkWords.gap) {
                Pointer().fill(accent)
                    .frame(width: 8 * scale, height: 10 * scale)
                    .rotationEffect(.degrees(asksForLink ? 90 : 0))
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 * scale }
                Words(linkLabel, Blade.Size.action, .medium, Blade.ink)
                if showsAside, let aside { Words(aside) }
            }
        }
        .buttonStyle(EngravedStyle())
        .accessibilityLabel(linkLabel)
        .accessibilityHint(model.phase.isReady ? "Shows what you can do with the connection" : "")
    }

    /// Short words after the state of the connection: whose it is, or what to know first.
    private var aside: String? {
        if asksForLink { return model.rememberedName }
        if model.blockedBuild != nil { return "Controls are off." }
        return model.hasRidden ? nil : "No drive? It starts locked."
    }

    /// What to do next.
    private var advice: String {
        switch model.phase {
        case .ready:
            return model.blockedBuild == nil ? "No drive after switching on? The bike starts locked."
                : "This app only writes protocol v1, display build 221122."
        case .poweredOff: return "Turn Bluetooth on in Control Center."
        case .unauthorized: return "Allow Bluetooth for RX Ride in iOS Settings."
        case .unsupported: return "This device cannot reach the bike."
        case .idle: return model.rememberedName == nil ? "Switch the bike on, then choose its display."
            : "Switch the bike on and close the SUPER73 app."
        case .starting, .scanning, .connecting, .discovering, .signingIn: return "Keep the bike on and near the phone."
        case .signInRefused: return "Check the sign-in key, then reconnect."
        case let .failed(reason):
            // The reason can be a sentence from iOS, and all of it is here.
            let end = reason.hasSuffix(".") ? "" : "."
            return "\(reason)\(end) Switch the bike on, close the SUPER73 app, reconnect."
        }
    }

    private var linkLabel: String {
        if case .failed = model.phase { return "Connection failed" }
        return model.phase.label
    }

    /// The name or the hint goes first when "Take apart" needs the room.
    private var showsAside: Bool {
        guard !column, let aside else { return false }
        let apart = Blade.width(pit.isApart ? "Put together" : "Take apart", Blade.Size.action * scale, .medium)
        return LinkWords(room: LinkWords.room(layout, apart: apart), scale: scale,
                         label: Blade.width(linkLabel, Blade.Size.action * scale, .medium),
                         aside: Blade.width(aside, Blade.Size.caption * scale)).showsAside
    }

    private var grid: ScreenGrid {
        ScreenGrid(layout, asksForLink: asksForLink, adviceLines: asksForLink ? adviceLines : 1,
                   actionRows: asksForLink ? actionRows.count : 1, scale: scale)
    }

    private var adviceLines: Int {
        let size = Blade.Size.caption * scale
        // A little less than there is, because SwiftUI rounds every word up to whole pixels.
        return LineBreaks.lines(advice.split(separator: " ").map { Blade.width(String($0), size) }, space: LineBreaks.space * size,
                                width: layout.width - 2 * Blade.margin - 8).count
    }

    private struct Action {
        let title: String
        var isOff = false
        let run: () -> Void
    }

    private static let between = 20.0

    /// Which buttons stand together, so that none reaches the ruler.
    private var actionRows: [[Int]] {
        LineBreaks.lines(actions.map { Blade.width($0.title, Blade.Size.action * scale, .medium) }, space: Self.between,
                         width: ScreenGrid.actionRoom(layout)).map { $0.map(\.index) }
    }

    private var actions: [Action] {
        let isBusy = model.wheelieSnap.mode.isActive
        switch model.phase {
        case .ready:
            return [
                Action(title: "How to unlock") { pit.open(.parkLock) },
                Action(title: "Change display", isOff: isBusy, run: onChoose),
                Action(title: "Disconnect", isOff: isBusy) {
                    pit.showsLink = false
                    model.link.disconnect(forget: false)
                },
            ]
        case .unauthorized:
            return [Action(title: "Open Settings", run: openSettings)]
        case .unsupported, .poweredOff:
            return []
        case .signInRefused:
            return [Action(title: "Reconnect") { model.link.reconnect() }, Action(title: "Sign-in key") { pit.open(.key) },
                    Action(title: "Change display", isOff: isBusy, run: onChoose)]
        default:
            guard model.rememberedName != nil else { return [Action(title: "Choose display", isOff: isBusy, run: onChoose)] }
            return [Action(title: "Reconnect") { model.link.reconnect() },
                    Action(title: "Change display", isOff: isBusy, run: onChoose)]
        }
    }

    private func button(_ action: Action) -> some View {
        Button(action: action.run) {
            Words(action.title, Blade.Size.action, .medium, Blade.ink)
                .overlay(alignment: .leadingFirstTextBaseline) {
                    Blade.line.frame(height: 1).alignmentGuide(.firstTextBaseline) { $0[.top] - 5 }
                }
        }
        .buttonStyle(EngravedStyle())
        .disabled(action.isOff)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    // MARK: - What it says

    private func speedText(_ mps: Double) -> String {
        String(Int(unit.speed(kmh: Units.mpsToKmh(mps)).rounded()))
    }

    private var displaySpeed: String? {
        model.displaySpeedKmh.map { "Display \(fmt(unit.speed(kmh: $0), 1)) \(unit.label)" }
    }

    private var locationNote: String {
        "Location is off. No GPS speed, distance or range. Turn it on in iOS Settings."
    }

    private var amps: String { model.reading.map(PowerSeries.amps.full) ?? "no reading" }
    private var battery: String { model.liveBatteryPct.map { "\($0) %" } ?? "no reading" }
    private var batteryLabel: String {
        (model.liveBatteryPct ?? 100) <= BatteryPlace.low ? "Battery low, unverified" : "Battery, unverified"
    }

    private var lights: String { model.phase.isReady ? model.control.map { $0.light ? "On" : "Off" } ?? "no reading" : "no reading" }
    private var canSwitchLights: Bool { model.phase.isReady && model.blockedBuild == nil && model.control != nil }
    private func switchLights() {
        guard let now = model.control else { return }
        Feel.click()
        model.setLight(!now.light)
    }

    private var rideAction: String { model.currentTrip == nil ? "Start ride" : "End ride" }
    private var rideLabel: String {
        guard let trip = model.currentTrip else { return "Not recording" }
        return "\(fmt(unit.distance(meters: trip.meters), 2)) \(unit.distanceLabel), \(durationText(trip.duration))"
    }
    private func startOrEnd() {
        Feel.lock()
        if model.currentTrip == nil { model.startTrip() } else { model.endTrip() }
    }
}
