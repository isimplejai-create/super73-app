import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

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
                parkLockSection

                Section("Display") {
                    LabeledContent("Remembered", value: model.rememberedName ?? "none")
                    if model.rememberedName != nil {
                        Button("Forget this display", role: .destructive) { model.forgetDevice() }
                            .disabled(model.wheelieSnap.mode.isActive)
                    }
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                }

                Section("Location") {
                    LabeledContent("Permission", value: locationText)
                    if model.locationStatus == .notDetermined {
                        Button("Allow location") { model.requestLocation() }
                    }
                }

                Section {
                    Text(AppBuild.label(info: Bundle.main.infoDictionary))
                        .font(.footnote).foregroundColor(.secondary)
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
        Section {
            Stepper(value: $model.settings.wheelie.limitDeg, in: WheelieSettings.limitRange, step: WheelieSettings.limitStep) {
                Text("Limit angle: \(model.settings.wheelie.limitDeg)°")
            }
            Picker("Max power", selection: $model.settings.wheelie.maxEighths) {
                ForEach(WheelieSettings.maxChoices, id: \.self) { k in
                    Text("\(WheelieSettings.percent[k]) %").tag(k)
                }
            }
            Button("First-ride settings (10°, 50 %)") { model.settings.wheelie = WheelieSettings() }
            Toggle("r341, r345 or r346 is flashed (shows the wheelie screen)", isOn: $model.settings.acknowledgedR341)
            Toggle("Allow ARM when the firmware version cannot be read", isOn: $model.allowUnreadableVersion)
                .disabled(!model.phase.isReady)
        } header: {
            Text("Wheelie assist")
        } footer: {
            Text("The last switch can be turned on only while connected, and it goes off when the bike disconnects. Use it only if you flashed r341, r345 or r346 yourself. A bike that reports any other version is always refused.")
        }
        .disabled(model.wheelieSnap.mode.isActive)
    }

    private var parkLockSection: some View {
        Section {
            Text("The bike starts locked every time it is switched on. Locked means no drive from the throttle or the pedals at any level.")
            Text("To unlock, close the throttle, keep the pedals still, and set these levels on the bike's display: +3, +2, +3, +4. It unlocks about 0.2 s after the throttle has been closed. The code ends at +4, where the throttle has full power, so go down to the level you want to ride before you open it.")
            Text("To lock, stand still with the throttle closed and go from level 0 to +4 within 4 seconds on the bike's display.")
            Text("Check the lock on level ground. Keep the throttle closed and go down until the display shows level 0. Then open the throttle slowly. A locked bike gives nothing at any level; an unlocked one pulls gently at level 0. On a hill an unlocked bike can look locked. Never check at +4, where an unlocked bike has full power.")
            Text("For the 20 mph cap, set +1, +2, +1, 0 on the display while unlocked. The unlock code lifts the cap.")
        } header: {
            Text("Park lock")
        } footer: {
            Text("The app never sends these codes. The lock is not a brake and will not hold the bike on a slope. If drive stops in the middle of a ride, the controller may have restarted: stop, then unlock it again. If you did not switch the bike off yourself, the restart is a fault: write down what you were doing. If it happens a second time, stop riding and go back to r339.")
        }
        .font(.callout)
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
