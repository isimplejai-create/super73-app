import SwiftUI

/// Dashboard and controls.
struct RideView: View {
    @EnvironmentObject var model: AppModel
    @State private var showPicker = false

    private var unit: SpeedUnit { model.settings.unit }
    private var assistActive: Bool { model.wheelieSnap.mode.isActive }
    private var protocolBlocked: Bool {
        if let r = model.firmwareRevision { return r != "221122" }
        return false
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 12) {
                    linkCard
                    speedCard
                    tiles
                    controlsCard
                    rideCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .navigationTitle("SUPER73 RX")
            .sheet(isPresented: $showPicker) { DevicePickerView() }
        }
        .navigationViewStyle(.stack)
    }

    private var linkCard: some View {
        Card {
            HStack {
                StatusPill(text: model.phase.label, color: model.phase.color)
                Spacer()
                if let n = model.rememberedName { Text(n).font(.footnote).foregroundColor(.secondary).lineLimit(1) }
            }
            if protocolBlocked, let r = model.firmwareRevision {
                Text("Display build \(r) is not protocol v1 (221122). This app only writes v1 commands, so controls are off.")
                    .font(.footnote).foregroundColor(Palette.warn)
            }
            HStack {
                Button(model.rememberedName == nil ? "Choose display" : "Change display") { showPicker = true }
                    .buttonStyle(.bordered)
                    .disabled(assistActive)
                Spacer()
                if model.phase.isReady {
                    Button("Disconnect") { model.link.disconnect(forget: false) }
                        .buttonStyle(.bordered)
                        .disabled(assistActive)
                } else if model.rememberedName != nil {
                    Button("Reconnect") { model.link.reconnect() }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var speedCard: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(fmt(model.gpsSpeedMps.map { unit == .mph ? Units.mpsToMph($0) : Units.mpsToKmh($0) }))
                    .font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
                Text(unit.label).foregroundColor(.secondary)
                Spacer()
            }
            Text("GPS speed").font(.caption).foregroundColor(.secondary)
            if let k = model.displaySpeedKmh {
                Text("Display: \(fmt(unit.speed(kmh: k), 1)) \(unit.label)  (decode not yet verified on this bike)")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private var tiles: some View {
        let range = model.estimatedRangeMiles.map { unit.distance(miles: $0) }
        let whmi = model.whPerMileForCurrentMode.map { unit.energy(whPerMile: $0) }
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            Tile(title: "Battery", value: model.batteryPct.map { "\($0)" } ?? "--", unit: "%",
                 note: model.batteryPct == nil ? "not reported yet" : "from display (unverified decode)")
            Tile(title: "Assist", value: model.currentAssist.map(assistLabel) ?? "--")
            Tile(title: "Lights", value: model.control.map { $0.light ? "On" : "Off" } ?? "--")
            Tile(title: "Ride distance", value: fmt(model.currentTrip.map { unit.distance(meters: $0.meters) }, 2),
                 unit: unit.distanceLabel, note: "GPS")
            Tile(title: "Energy (estimate)", value: fmt(whmi, 1), unit: unit.energyLabel,
                 note: whmi == nil ? "needs 2 % drop and 0.5 mi" : "1 % = about 8.5 Wh")
            Tile(title: "Range, this mode (estimate)", value: fmt(range, 0), unit: unit.distanceLabel,
                 note: "from battery % over GPS distance")
            Tile(title: "Display range", value: fmt(model.displayRangeKm.map { unit.distance(meters: Double($0) * 1000) }, 0),
                 unit: unit.distanceLabel, note: "the display's own estimate")
            Tile(title: "Odometer", value: fmt(model.odometerM.map { unit.distance(meters: Double($0)) }, 0),
                 unit: unit.distanceLabel)
        }
    }

    private var controlsCard: some View {
        Card {
            Text("Assist").font(.headline)
            HStack(spacing: 12) {
                assistButton(up: false)
                Text(model.currentAssist.map(assistLabel) ?? "--")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity)
                assistButton(up: true)
            }
            Text("Each tap moves one level.").font(.caption).foregroundColor(.secondary)
            if let n = model.assistNotice {
                Text(n).font(.footnote).foregroundColor(Palette.warn)
            }
            Text("No drive after switching on? The bike starts locked. Settings > Park lock shows how to unlock it.")
                .font(.footnote).foregroundColor(.secondary)
            Toggle(isOn: Binding(get: { model.control?.light ?? false }, set: { model.setLight($0) })) {
                Text("Lights").font(.headline)
            }
            .disabled(!model.phase.isReady || protocolBlocked)
        }
    }

    private func assistButton(up: Bool) -> some View {
        let level = model.currentAssist
        let atEnd = up ? (level ?? 4) >= 4 : (level ?? 0) <= 0
        let enabled = !atEnd && !assistActive && !protocolBlocked
        return Button {
            model.stepAssist(up: up)
        } label: {
            Image(systemName: up ? "plus" : "minus")
                .font(.title2.weight(.bold))
                .frame(width: 84, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.2)))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(up ? "Assist up one level" : "Assist down one level")
    }

    private var rideCard: some View {
        Card {
            if let t = model.currentTrip {
                Text("Recording a ride").font(.headline)
                Text("\(fmt(unit.distance(meters: t.meters), 2)) \(unit.distanceLabel) in \(durationText(t.duration))")
                    .foregroundColor(.secondary)
                Button(role: .destructive) { model.endTrip() } label: {
                    Text("End ride").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            } else {
                Button { model.startTrip() } label: {
                    Text("Start ride").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                if model.locationStatus == .denied || model.locationStatus == .restricted {
                    Text("Location is off for this app, so GPS speed, distance and range cannot be measured. Turn it on in iOS Settings.")
                        .font(.footnote).foregroundColor(Palette.warn)
                }
            }
        }
    }
}

func durationText(_ s: TimeInterval) -> String {
    let m = Int(s) / 60, h = m / 60
    return h > 0 ? "\(h) h \(m % 60) min" : "\(m) min"
}
