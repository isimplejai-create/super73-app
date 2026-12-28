import SwiftUI
import UIKit

struct WheelieView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationView {
            Group {
                if model.settings.acknowledgedR341 {
                    WheelieMainView()
                } else {
                    R341GateView()
                }
            }
            .navigationTitle("Wheelie assist")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }
}

/// Shown until the rider confirms the controller runs r341, r345, r346 or r350. The codes mean something else on other firmware.
struct R341GateView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("The wheelie assist needs controller firmware r341, r345, r346 or r350")
                    .font(.title2.weight(.bold))
                Text("On other firmware the same codes give the wrong power. Continue only if r341, r345, r346 or r350 is on your controller.")
                Text("The assist cuts +4 power as the front wheel comes up. It cannot push the front down. The rear brake is your backup: cover it on every lift.")
                Text("First ride: limit 10°, max power 50 %, open space, gear on. Raise one setting at a time.")
                Button {
                    model.settings.acknowledgedR341 = true
                } label: {
                    Text("r341, r345, r346 or r350 is on my controller").frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.warn)
            }
            .padding(16)
        }
    }
}

struct WheelieMainView: View {
    @EnvironmentObject var model: AppModel
    @State private var logURL: URL? = nil

    private var snap: WheelieSnapshot { model.wheelieSnap }
    private var settings: WheelieSettings { model.settings.wheelie }
    private var active: Bool { snap.mode.isActive }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                statusRow
                warningCard
                gaugeCard
                checksCard
                calibrationCard
                settingsCard
                versionCard
                lightsCard
                logCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.wheelie.setScreenAwake(true)
            model.wheelie.startMotion()
            model.link.measureLink()
        }
        .onDisappear {
            model.wheelie.leaveScreen()
            model.wheelie.setScreenAwake(false)
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: Status

    private var versionPill: StatusPill {
        switch model.versionStatus {
        case let .some(.accepted(n)):
            return StatusPill(text: "firmware r\(min(n, 350))", color: Palette.ok)
        case let .some(.other(n)):
            return StatusPill(text: "firmware r\(n), needs \(BikeProtocol.acceptedNames)", color: Palette.danger)
        case .some(.unknown), .none:
            return StatusPill(text: model.allowUnreadableVersion ? "firmware confirmed by you" : "firmware not read",
                              color: Palette.warn)
        }
    }

    private var modeColor: Color {
        switch snap.mode {
        case .armed: return Palette.ok
        case .faulted, .stopping, .linkLost: return Palette.warn
        case .idle: return .gray
        }
    }

    private var statusRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                StatusPill(text: snap.mode.label, color: modeColor)
                StatusPill(text: model.phase.label, color: model.phase.color)
                versionPill
                StatusPill(text: snap.calibrationDate == nil ? "not calibrated" : "calibrated",
                           color: snap.calibrationDate == nil ? Palette.warn : Palette.ok)
            }
        }
    }

    private var warningCard: some View {
        Card {
            Text("This only cuts +4 power. It cannot push the front down. The rear brake is your backup: cover it on every lift.")
                .font(.callout.weight(.semibold))
            Text("Never tap ARM with the throttle open or while pedalling. Until the throttle has been closed for a moment, +4 is not limited.")
                .font(.footnote)
            Text("ARM does not change the level. Put the bike at +4 on its display yourself. The assist limits +4 only.")
                .font(.footnote)
            Text("If the app stops or loses the bike while armed, close the throttle. If the limit had started, +4 may give no throttle power until you reconnect and tap STOP, or turn the bike off and on. If it had not started, +4 is not limited. Levels 0 to +3 are unaffected.")
                .font(.footnote)
            Text("Stay on this screen. Leaving it, or locking the phone, sends STOP.")
                .font(.footnote)
            if let level = model.currentAssist, level != 4 {
                Text("The bike is at \(assistLabel(level)) now, not +4.")
                    .font(.footnote.weight(.semibold)).foregroundColor(Palette.warn)
            }
        }
    }

    // MARK: Gauge

    private var angleText: String {
        snap.calibrationDate == nil ? "--" : String(format: "%+.0f°", snap.pitch)
    }

    /// While armed this is the limit the app asks for, never the power as a fact: the app cannot see whether the
    /// throttle has been closed since ARM.
    private var levelText: String {
        guard let k = snap.level, (0...8).contains(k) else {
            return snap.mode.isArmed ? "close the throttle" : "calibrate first"
        }
        let percent = WheelieSettings.percent[k]
        return snap.mode.isArmed ? "limit \(percent) % after a closed throttle" : "preview: \(percent) % power"
    }

    private var sensorText: String {
        let motion = String(format: "motion %.0f Hz", snap.motionHz)
        let write = snap.medianAckMs.map { String(format: "write time %.0f ms", $0) } ?? "write time not measured"
        return motion + ", " + write
    }

    private var gaugeCard: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(angleText)
                    .font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                Spacer()
                Text(levelText)
                    .font(.callout.weight(.semibold)).multilineTextAlignment(.trailing)
            }
            PitchBar(pitch: snap.pitch, limit: Double(settings.limitDeg), band: ControlLaw.band)
                .frame(height: 22)
            HStack(spacing: 4) {
                ForEach(0...8, id: \.self) { k in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(k == snap.level ? Palette.accent : Color(white: k > settings.maxEighths ? 0.12 : 0.24))
                        .frame(height: 16)
                }
            }
            Text(sensorText).font(.caption).foregroundColor(.secondary)
        }
    }

    // MARK: Checks and calibration

    @ViewBuilder private var checksCard: some View {
        if !active {
            Card {
                Text("Ready to arm?").font(.headline)
                if snap.blockers.isEmpty {
                    Text("Yes. Close the throttle and stop pedalling before you tap ARM.").font(.callout)
                } else {
                    ForEach(snap.blockers, id: \.self) { reason in
                        Text(reason).font(.callout).foregroundColor(Palette.warn)
                    }
                }
            }
        }
    }

    private var calibrationCard: some View {
        Card {
            Text("Calibration").font(.headline)
            Text("Calibrate every ride, with the phone already in its mount and both wheels on the ground. Keep the bike locked or at level 0 while you do it, and lift by the stem or the fork, not by the throttle grip. Tap Calibrate and hold still. When asked, lift the front wheel about a hand's height and hold it there. Then set it down: the angle should read about 0, and go up when the front goes up.")
                .font(.footnote).foregroundColor(.secondary)
            if let m = snap.calibrationStep { Text(m).font(.callout.weight(.semibold)) }
            Button { model.wheelie.beginCalibration() } label: {
                Text("Calibrate").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(active)
        }
    }

    private var lightsCard: some View {
        Card {
            Toggle(isOn: Binding(get: { model.control?.light ?? false }, set: { model.setLight($0) })) {
                Text("Lights").font(.headline)
            }
            .disabled(!model.phase.isReady)
        }
    }

    // MARK: Settings

    private var settingsCard: some View {
        Card {
            Text("Limit").font(.headline)
            Stepper(value: Binding(get: { settings.limitDeg }, set: { model.settings.wheelie.limitDeg = $0 }),
                    in: WheelieSettings.limitRange, step: WheelieSettings.limitStep) {
                Text("Limit angle: \(settings.limitDeg)°")
            }
            Text("The assist allows no +4 power at this angle or above. Power starts to fade 12° below it.")
                .font(.caption).foregroundColor(.secondary)
            Picker("Max power", selection: Binding(get: { settings.maxEighths }, set: { model.settings.wheelie.maxEighths = $0 })) {
                ForEach(WheelieSettings.maxChoices, id: \.self) { k in
                    Text("\(WheelieSettings.percent[k]) %").tag(k)
                }
            }
            .pickerStyle(.segmented)
            Text("Max power: the most +4 power the assist allows. On level ground these settings give \(ControlLaw.groundPercent(settings)) %.")
                .font(.caption).foregroundColor(.secondary)
            Text("From computer tests: at 130 lb, a 10° limit at 50 % cleared every lift up to 90 degrees per second, but at 90 the front comes down hard. Lifts of 100 degrees per second or more go over at any setting.")
                .font(.caption).foregroundColor(.secondary)
        }
        .disabled(active)
        .opacity(active ? 0.5 : 1)
    }

    @ViewBuilder private var versionCard: some View {
        switch model.versionStatus {
        case .some(.accepted):
            EmptyView()
        case let .some(.other(n)):
            Card {
                Text("Controller firmware").font(.headline)
                Text("The assist needs controller firmware 341, 345, 346 or 350. The bike reports \(n).")
                    .font(.footnote).foregroundColor(Palette.danger)
            }
        case .some(.unknown), .none:
            Card {
                Text("Controller firmware").font(.headline)
                Text("The controller version has not been read. Continue only if you flashed r341, r345, r346 or r350 yourself. On any other firmware these settings give the wrong power.")
                    .font(.footnote)
                Toggle("Allow ARM for this connection", isOn: $model.allowUnreadableVersion)
                    .disabled(!model.phase.isReady || active)
            }
        }
    }

    private var logCard: some View {
        Card {
            Text("Assist log").font(.headline)
            Text("\(snap.sent) writes confirmed, \(snap.failed) not confirmed. The log holds the angle, rate, level, code and write time.")
                .font(.footnote).foregroundColor(.secondary)
            HStack {
                Button("Prepare log") { model.wheelie.exportLog { logURL = $0 } }
                    .buttonStyle(.bordered)
                if let url = logURL {
                    ShareLink(item: url) { Label("Share log", systemImage: "square.and.arrow.up") }
                }
            }
            .disabled(active)   // a share sheet would cover STOP
        }
    }

    // MARK: Bottom bar: ARM and STOP, always on screen

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if snap.mode.isArmed {
                Text("ARMED: close the throttle for a moment. Until then +4 is not limited.")
                    .font(.headline)
                    .foregroundColor(.black)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.warn))
            }
            if let m = snap.message {
                Text(m)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !active { armButton }
            stopButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var armButton: some View {
        let ready = snap.blockers.isEmpty
        return Button {
            model.wheelie.arm()
        } label: {
            Text("ARM")
                .font(.title2.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 16).fill(ready ? Palette.accent : Color(white: 0.2)))
        .foregroundColor(ready ? .black : .secondary)
        .disabled(!ready)
    }

    private var stopButton: some View {
        Button {
            model.wheelie.stop()
        } label: {
            Text("STOP")
                .font(.system(size: active ? 44 : 24, weight: .heavy))
                .frame(maxWidth: .infinity, minHeight: active ? 120 : 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.danger))
        .foregroundColor(.white)
        .disabled(!(snap.canStop || active))
        .opacity(snap.canStop || active ? 1 : 0.4)
        .accessibilityLabel("Stop the wheelie assist")
    }
}

/// Horizontal bar from -10 to limit + 10 degrees, with the fade band and the limit marked.
struct PitchBar: View {
    let pitch: Double
    let limit: Double
    let band: Double

    var body: some View {
        GeometryReader { geo in
            let lo = -10.0, hi = limit + 10
            let w = geo.size.width
            let x = { (v: Double) -> CGFloat in CGFloat((min(max(v, lo), hi) - lo) / (hi - lo)) * w }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.18))
                Rectangle().fill(Palette.warn.opacity(0.35))
                    .frame(width: x(limit) - x(limit - band))
                    .offset(x: x(limit - band))
                Rectangle().fill(Palette.danger.opacity(0.5))
                    .frame(width: w - x(limit))
                    .offset(x: x(limit))
                Rectangle().fill(Color.white)
                    .frame(width: 3)
                    .offset(x: x(pitch) - 1.5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
