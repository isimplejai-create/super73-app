import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdvanced = false

    var body: some View {
        NavigationView {
            Form {
                Section("Units") {
                    Picker("Speed and distance", selection: $model.settings.unit) {
                        ForEach(SpeedUnit.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    TextField("Default key (20 bytes of FF)", text: $model.settings.keyHex)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !model.keyIsValid {
                        Text("Needs exactly 40 hex digits (spaces and colons are fine). The default key is used until then.")
                            .font(.caption).foregroundColor(Palette.warn)
                    }
                } header: {
                    Text("Sign-in key")
                } footer: {
                    Text("Leave empty for the factory key. A wrong key makes the display drop the connection; the app then stops reconnecting until you tap Reconnect.")
                }

                wheelieSection

                Section("Display") {
                    LabeledContent("Remembered", value: model.rememberedName ?? "none")
                    if model.rememberedName != nil {
                        Button("Forget this display", role: .destructive) { model.forgetDevice() }
                    }
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                }

                Section("Location") {
                    LabeledContent("Permission", value: locationText)
                    if model.locationStatus == .notDetermined {
                        Button("Allow location") { model.requestLocation() }
                    }
                }
            }
            .navigationTitle("Settings")
        }
        .navigationViewStyle(.stack)
    }

    private var locationText: String {
        switch model.locationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return "allowed"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "not asked yet"
        @unknown default: return "unknown"
        }
    }

    private var wheelieSection: some View {
        let active = model.wheelieSnap.mode.isActive
        return Section {
            Stepper(value: $model.settings.wheelie.limitDeg, in: WheelieSettings.limitRange, step: WheelieSettings.limitStep) {
                Text("Limit angle: \(Int(model.settings.wheelie.limitDeg))°")
            }
            Picker("Max power", selection: $model.settings.wheelie.maxPowerPct) {
                ForEach(WheelieSettings.maxPowerChoices, id: \.self) { Text("\($0) %").tag($0) }
            }
            Button("First-ride defaults (16°, 50 %)") {
                model.settings.wheelie.limitDeg = 16
                model.settings.wheelie.maxPowerPct = 50
            }
            DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                Stepper(value: $model.settings.wheelie.bandDeg, in: WheelieSettings.bandRange, step: 1) {
                    Text("Fade band: \(Int(model.settings.wheelie.bandDeg))°")
                }
                Stepper(value: $model.settings.wheelie.lookUpS, in: WheelieSettings.lookUpRange, step: 0.05) {
                    Text(String(format: "Look-ahead rising: %.2f s", model.settings.wheelie.lookUpS))
                }
                Stepper(value: $model.settings.wheelie.lookDownS, in: WheelieSettings.lookDownRange, step: 0.05) {
                    Text(String(format: "Look-ahead falling: %.2f s", model.settings.wheelie.lookDownS))
                }
                Button("Design defaults (12°, 0.30 s, 0.15 s)") {
                    model.settings.wheelie.bandDeg = 12
                    model.settings.wheelie.lookUpS = 0.30
                    model.settings.wheelie.lookDownS = 0.15
                }
            }
            Toggle("r340 is flashed (shows the wheelie screen)", isOn: $model.settings.acknowledgedR340)
            Toggle("Allow arming when the display reports no controller version", isOn: $model.settings.allowUnreadableVersion)
        } header: {
            Text("Wheelie assist")
        } footer: {
            Text("A version the display reports as anything other than 340 always refuses arming. Settings cannot change while the assist is armed.")
        }
        .disabled(active)
    }
}

struct DiagnosticsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        List {
            Section("Link") {
                LabeledContent("State", value: model.phase.label)
                LabeledContent("Display build", value: model.firmwareRevision ?? "not read")
                LabeledContent("Write ack, median", value: model.ackMedianMs.map { String(format: "%.0f ms", $0) } ?? "--")
                LabeledContent("Write ack, last", value: model.ackLastMs.map { String(format: "%.0f ms", $0) } ?? "--")
                LabeledContent("Controller version", value: model.controllerVersionRaw.map { String(format: "0x%08X", $0) } ?? "not read")
            }
            Section {
                ForEach(model.records.values.sorted { $0.id < $1.id }) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(String(format: "%04X", Int(r.id))).font(.body.monospaced().weight(.semibold))
                            Text(r.kind).foregroundColor(.secondary)
                            Spacer()
                            Text(r.at.formatted(date: .omitted, time: .standard)).font(.caption).foregroundColor(.secondary)
                        }
                        Text(r.hex).font(.caption.monospaced())
                    }
                }
            } header: {
                Text("Records seen")
            } footer: {
                Text("0300, 0202, 0203 are documented. 0200 (battery) and 0201 (speed) are decoded from the controller's CAN layout and still need checking against the bike's screen.")
            }
            Section("Log") {
                ForEach(Array(model.logLines.suffix(60).enumerated()), id: \.offset) { item in
                    Text(item.element).font(.caption.monospaced())
                }
            }
        }
        .navigationTitle("Diagnostics")
    }
}
