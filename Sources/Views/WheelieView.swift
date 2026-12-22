import SwiftUI
import UIKit

struct WheelieView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationView {
            Group {
                if model.settings.acknowledgedR340 {
                    WheelieMainView()
                } else {
                    R340GateView()
                }
            }
            .navigationTitle("Wheelie assist")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }
}

/// Shown until the rider confirms the controller runs r340. Codes mean something else on older firmware.
struct R340GateView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("+4 wheelie assist requires controller firmware r340")
                    .font(.title2.weight(.bold))
                Text("This screen sends the r340 level codes on the drive-mode byte. On r339 or older firmware the same bytes mean different things (on r339, some of them remove the limit). Do not continue unless r340 is flashed.")
                Text("What it does: it only limits +4 power as the front rises toward your limit angle. It cannot push the front down; the motor cannot brake the wheel.")
                Text("This bike has no brake sensors, so a brake lever does not switch the assist off. Your ways out are: close the throttle, tap STOP, or lock the phone. If the phone, Bluetooth or the display stops, r340 fades the power out by itself within about half a second.")
                    .foregroundColor(Palette.warn)
                Text("First ride: limit 16 degrees, max power 50 %, open space, gear on. Raise one setting at a time.")
                Button {
                    model.settings.acknowledgedR340 = true
                } label: {
                    Text("r340 is flashed on my controller").frame(maxWidth: .infinity, minHeight: 50)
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
    private var s: WheelieSettings { model.settings.wheelie }
    private var active: Bool { snap.mode.isActive }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                statusRow
                gauge
                calibrationCard
                lightsCard
                settingsCard
                versionCard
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
            model.wheelie.stopMotion()
            model.wheelie.setScreenAwake(false)
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: Status

    private var versionText: (String, Color) {
        switch model.versionStatus {
        case .some(.r340): return ("r340", Palette.ok)
        case let .some(.other(n)): return ("r\(n): refused", Palette.danger)
        case .some(.unknown), .none:
            return (model.settings.allowUnreadableVersion ? "version unread (allowed)" : "version unread", Palette.warn)
        }
    }

    private var modeColor: Color {
        switch snap.mode {
        case .armed: return Palette.danger
        case .holdZero, .linkLost: return Palette.warn
        case .stopping: return Palette.warn
        case .idle: return .gray
        }
    }

    private var statusRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                StatusPill(text: model.phase.label, color: model.phase.color)
                StatusPill(text: versionText.0, color: versionText.1)
                StatusPill(text: snap.calibrationDate == nil ? "not calibrated" : "calibrated",
                           color: snap.calibrationDate == nil ? Palette.warn : Palette.ok)
                StatusPill(text: snap.mode.label, color: modeColor)
            }
        }
    }

    // MARK: Gauge

    private var gauge: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(snap.calibrationDate == nil ? "--" : String(format: "%+.0f°", snap.pitch))
                    .font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                Spacer()
                VStack(alignment: .trailing) {
                    Text("\(Int((snap.power * 100).rounded())) %").font(.title2.weight(.semibold)).monospacedDigit()
                    Text(active ? "power allowed" : "preview").font(.caption).foregroundColor(.secondary)
                }
            }
            PitchBar(pitch: snap.pitch, limit: s.limitDeg, band: s.bandDeg)
                .frame(height: 22)
            HStack(spacing: 4) {
                ForEach(0...8, id: \.self) { k in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(k <= snap.level && snap.level > 0 ? Palette.ok : Color(white: 0.2))
                        .frame(height: 16)
                }
            }
            Text(String(format: "rate %+.0f°/s · lean %.0f° · motion %.0f Hz · link %@", snap.rate, snap.lean, snap.motionHz,
                        snap.medianAckMs.map { String(format: "%.0f ms", $0) } ?? "not measured"))
                .font(.caption).foregroundColor(.secondary)
            if let r = snap.lastStop {
                Text("Last stop: \(r)").font(.caption).foregroundColor(Palette.warn)
            }
        }
    }

    // MARK: Calibration

    private var calibrationCard: some View {
        Card {
            Text("Mount calibration").font(.headline)
            Text("With the phone in its mount: tap Calibrate with the bike level and still, then lift the front wheel about a hand's height and hold it until it says done. Do it again whenever the phone is remounted.")
                .font(.footnote).foregroundColor(.secondary)
            if let m = snap.calibrationStep { Text(m).font(.callout) }
            if let d = snap.calibrationDate {
                Text("Calibrated \(d.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundColor(.secondary)
            }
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
            Text("Rider settings").font(.headline)
            Stepper(value: Binding(get: { s.limitDeg }, set: { model.settings.wheelie.limitDeg = $0 }),
                    in: WheelieSettings.limitRange, step: WheelieSettings.limitStep) {
                VStack(alignment: .leading) {
                    Text("Limit angle: \(Int(s.limitDeg))°")
                    Text("No power at and above it; the fade starts \(Int(s.bandDeg))° below.").font(.caption).foregroundColor(.secondary)
                }
            }
            if s.limitDeg > 24 {
                Text("Keep the limit at least 10° under your balance point (estimated about 35°).")
                    .font(.caption).foregroundColor(Palette.warn)
            }
            Picker("Max power", selection: Binding(get: { s.maxPowerPct }, set: { model.settings.wheelie.maxPowerPct = $0 })) {
                ForEach(WheelieSettings.maxPowerChoices, id: \.self) { Text("\($0) %").tag($0) }
            }
            .pickerStyle(.segmented)
            Text("Max power: the most +4 power the assist hands out.").font(.caption).foregroundColor(.secondary)
        }
        .disabled(active)
        .opacity(active ? 0.5 : 1)
    }

    private var versionCard: some View {
        Card {
            Text("Controller version").font(.headline)
            if let raw = model.controllerVersionRaw {
                Text(String(format: "Display reports 0x%08X", raw)).font(.footnote.monospaced())
            } else {
                Text("The display has not reported a controller version (record FAFA).").font(.footnote)
            }
            switch model.versionStatus {
            case let .some(.other(n)):
                Text("This reads as r\(n). Arming is refused: the r340 codes would mean something else.")
                    .font(.footnote).foregroundColor(Palette.danger)
            case .some(.unknown), .none:
                Text("Arming needs a readable 340, or the 'allow unreadable version' switch in Settings.")
                    .font(.footnote).foregroundColor(.secondary)
            case .some(.r340):
                Text("r340 confirmed.").font(.footnote).foregroundColor(Palette.ok)
            }
        }
    }

    private var logCard: some View {
        Card {
            Text("Assist log").font(.headline)
            Text("Sent \(snap.sent) packets, \(snap.failed) failed. The log holds pitch, rate, level, code and write times.")
                .font(.footnote).foregroundColor(.secondary)
            HStack {
                Button("Prepare log") { model.wheelie.exportLog { logURL = $0 } }.buttonStyle(.bordered)
                if let u = logURL {
                    ShareLink(item: u) { Label("Share CSV", systemImage: "square.and.arrow.up") }
                }
            }
        }
    }

    // MARK: Bottom bar: ARM / STOP

    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: 8) {
            if active {
                Button {
                    model.wheelie.stop("STOP tapped")
                } label: {
                    Text("STOP")
                        .font(.system(size: 44, weight: .heavy))
                        .frame(maxWidth: .infinity, minHeight: 130)
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: 18).fill(Palette.danger))
                .foregroundColor(.white)
                .accessibilityLabel("Stop wheelie assist")
                Text("Armed on +4. Power engages after the throttle has been closed for a moment.")
                    .font(.caption).foregroundColor(.secondary)
            } else {
                if !snap.blockers.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(snap.blockers, id: \.self) { b in
                            Text("• " + b).font(.caption).foregroundColor(Palette.warn)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    model.wheelie.arm()
                } label: {
                    Text(armTitle)
                        .font(.title2.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: 16).fill(snap.blockers.isEmpty ? Palette.accent : Color(white: 0.2)))
                .foregroundColor(snap.blockers.isEmpty ? .black : .secondary)
                .disabled(!snap.blockers.isEmpty)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var armTitle: String {
        switch snap.mode {
        case .holdZero, .linkLost: return "ARM again"
        default: return "ARM (sets +4)"
        }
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
