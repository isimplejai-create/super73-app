import SwiftUI

/// A page that covers the screen, on black, with the way back above it.
struct PageView<Content: View, Side: View>: View {
    let title: String
    let onBack: () -> Void
    @ViewBuilder let content: Content
    /// Beside the way back.
    @ViewBuilder let side: Side

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                BackButton(text: "Back", onBack: onBack)
                Spacer(minLength: 16)
                side
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Words(title, Blade.Size.title, .medium, Blade.ink).accessibilityAddTraits(.isHeader)
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(SinkingEdge())
        }
        .environment(\.wordsWrap, true)
        .padding(.horizontal, Blade.margin)
        // Touches end here, not at the bike underneath.
        .background(Color.black.ignoresSafeArea().onTapGesture {})
        .accessibilityAction(.escape, onBack)
    }
}

/// Whichever page is open.
struct PageHost: View {
    let page: Page
    let ride: UUID?
    let accent: Color
    let onBack: () -> Void

    var body: some View {
        switch page {
        case .connect: ConnectPage(accent: accent, onBack: onBack)
        case .key: KeyPage(onBack: onBack)
        case .wheelieSettings: WheelieSettingsPage(accent: accent, onBack: onBack)
        case .parkLock: ParkLockPage(onBack: onBack)
        case .diagnostics: DiagnosticsPage(onBack: onBack)
        case .ride: RidePage(id: ride, accent: accent, onBack: onBack)
        }
    }
}

// MARK: - Sign-in key

private struct KeyPage: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.wordScale) private var scale
    let onBack: () -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        PageView(title: "Sign-in key", onBack: onBack) {
            TextField("Sign-in key", text: $model.settings.keyHex,
                      prompt: Text("Default key (20 bytes of FF)").foregroundStyle(Blade.muted))
                .font(Blade.font(Blade.Size.row * scale, .medium).monospacedDigit())
                .foregroundStyle(Blade.ink)
                .tint(Blade.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isTyping)
                .frame(minHeight: Blade.touch * max(1, scale * 0.8))
                .overlay(alignment: .bottom) { (isTyping ? Blade.ink : Blade.line).frame(height: 1) }
                .contentShape(Rectangle())
                .onTapGesture { isTyping = true }
                .disabled(model.linkHold != nil)
            if let why = model.linkHold { Words(why, Blade.Size.caption, .medium, Blade.ink) }
            if !model.keyIsValid {
                Words("Needs exactly 40 hex digits (spaces and colons are fine). The default key is used until then.",
                      Blade.Size.caption, .medium, Blade.ink)
            }
            Words("Leave empty for the factory key. A wrong key makes the display drop the connection; the app then stops "
                + "reconnecting until you tap Reconnect.")
            if model.phase == .signInRefused && model.rememberedName != nil {
                VStack(alignment: .leading, spacing: 0) {
                    Words("The display refused the last sign-in.", Blade.Size.caption, .medium, Blade.ink)
                    Act("Reconnect") { model.link.reconnect() }
                }
            }
        } side: {
            if isTyping { Act("Done") { isTyping = false } }
        }
    }
}

// MARK: - Wheelie settings

private struct WheelieSettingsPage: View {
    @EnvironmentObject private var model: AppModel
    let accent: Color
    let onBack: () -> Void

    private var isBusy: Bool { model.wheelieSnap.mode.isActive }
    private var limit: Int { model.settings.wheelie.limitDeg }

    var body: some View {
        PageView(title: "Wheelie settings", onBack: onBack) {
            if isBusy { Words("Not while the wheelie assist is active.", Blade.Size.caption, .medium, Blade.ink) }
            Group {
                StepEntry(label: "Limit angle", value: "\(limit)°", canGoDown: limit > WheelieSettings.limitRange.lowerBound,
                          canGoUp: limit < WheelieSettings.limitRange.upperBound) { up in
                    // VoiceOver's swipe up and down does not ask whether the entry is off.
                    guard !isBusy else { return }
                    let new = limit + (up ? WheelieSettings.limitStep : -WheelieSettings.limitStep)
                    if WheelieSettings.limitRange.contains(new) { model.settings.wheelie.limitDeg = new }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Words("Max power", Blade.Size.row)
                    Acts {
                        ForEach(WheelieSettings.maxChoices, id: \.self) { k in
                            Pick(text: "\(WheelieSettings.percent[k]) %", isPicked: model.settings.wheelie.maxEighths == k,
                                 accent: accent) { model.settings.wheelie.maxEighths = k }
                        }
                    }
                }
                Act("First-ride settings (10°, 50 %)") {
                    Feel.click()
                    model.settings.wheelie = WheelieSettings()
                }
                Blade.rule.frame(height: 1)
                Toggle(isOn: $model.settings.acknowledgedR341) {
                    Words("r341, r345, r346 or r350 is flashed (shows the wheelie screen)", Blade.Size.row, .regular, Blade.ink)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $model.allowUnreadableVersion) {
                        Words("Allow ARM when the firmware version cannot be read", Blade.Size.row, .regular, Blade.ink)
                    }
                    .disabled(!model.phase.isReady)
                    if !model.phase.isReady { Words("Not connected.", Blade.Size.note, .medium, Blade.ink) }
                }
            }
            .disabled(isBusy)
            .toggleStyle(BoltStyle(accent: accent))
            Words("The last switch can be turned on only while connected, and it goes off when the bike disconnects. Use it only if "
                + "you flashed r341, r345, r346 or r350 yourself. A bike that reports any other version is always refused.")
        } side: {}
    }
}

// MARK: - Park lock and speed cap

private struct ParkLockPage: View {
    @EnvironmentObject private var model: AppModel
    let onBack: () -> Void

    /// Which visit this is, so that an old page cannot close a new one.
    @State private var visit: Int?

    /// While a code runs, the page has the name of what was asked for.
    private var running: String? { model.isSendingCode ? model.lock.progress?.goal.name : nil }

    private static let steps = [
        "The bike starts locked every time it is switched on. Locked means no drive from the throttle or the pedals at any level.",
        "To unlock, close the throttle, keep the pedals still, and set these levels on the bike's display: +3, +2, +3, +4. It unlocks about 0.2 s after the throttle has been closed. The code ends at +4, where the throttle has full power, so go down to the level you want to ride before you open it.",
        "To lock, stand still with the throttle closed and go from level 0 to +4 within 4 seconds on the bike's display.",
        "Check the lock on level ground. Keep the throttle closed and go down until the display shows level 0. Then open the throttle slowly. A locked bike gives nothing at any level; an unlocked one pulls gently at level 0. On a hill an unlocked bike can look locked. Never check at +4, where an unlocked bike has full power.",
        "For the 20 mph cap, set +1, +2, +1, 0 on the display while unlocked. The unlock code lifts the cap.",
    ]
    private static let warning = "The app sends these codes only when you hold one of the buttons above. The lock is not a brake and will not hold the bike on a slope. If drive stops in the middle of a ride, the controller may have restarted: stop, then unlock it again. If you did not switch the bike off yourself, the restart is a fault: write down what you were doing. If it happens a second time, stop riding and go back to r339."

    var body: some View {
        VStack(spacing: 0) {
            PageView(title: running ?? "Lock and speed cap", onBack: { leave(); onBack() }) {
                LockControls(lock: model.lock, level: model.currentAssist)
                // While a code runs there is only that. The page is short then, so all of it is in sight.
                if !model.isSendingCode {
                    Blade.rule.frame(height: 1)
                    ForEach(Self.steps, id: \.self) { Words($0, Blade.Size.place, .regular, Blade.ink) }
                    Blade.rule.frame(height: 1)
                    Words(Self.warning)
                }
            } side: {}
            LockCancel(lock: model.lock)
        }
        // Not on the buttons themselves: a list takes away what is scrolled out of sight.
        .onAppear {
            let mine = visit ?? model.lock.newPage()
            visit = mine
            model.lock.openPage(mine)
        }
        .onDisappear(perform: leave)
    }

    private func leave() {
        if let visit { model.lock.leavePage(visit) }
    }
}

// MARK: - Diagnostics

private struct DiagnosticsPage: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.drawLimit) private var limit
    let onBack: () -> Void

    var body: some View {
        PageView(title: "Diagnostics", onBack: onBack) {
            VStack(alignment: .leading, spacing: 8) {
                Entry(label: "State", value: model.phase.label)
                Entry(label: "Display build", value: model.build.value ?? "not read", note: model.build.isOld ? OldReading.words : nil)
                Entry(label: "Write ack, median", value: model.ackMedianMs.map { String(format: "%.0f ms", $0) } ?? "--",
                      note: old(model.ackMedianMs))
                Entry(label: "Write ack, last", value: model.ackLastMs.map { String(format: "%.0f ms", $0) } ?? "--",
                      note: old(model.ackLastMs))
                Entry(label: "Controller version, raw", value: model.controllerVersionRaw.map { String(format: "0x%08X", $0) } ?? "not read")
                Entry(label: "Drawing", value: limit.words)
            }
            heading("Records seen")
            ForEach(model.records.values.sorted { $0.id < $1.id }) { r in
                VStack(alignment: .leading, spacing: 0) {
                    Entry(label: String(format: "%04X", Int(r.id)) + " " + r.kind, value: r.at.formatted(date: .omitted, time: .standard))
                    Words(r.hex, Blade.Size.caption, .regular, Blade.ink)
                }
            }
            Words("0300, 0202, 0203 are documented. 0200 (battery) and 0201 (speed) are decoded from the controller's CAN layout "
                + "and still need checking against the bike's screen.", Blade.Size.note)
            heading("Log")
            // One text for all of them: hundreds of separate words would make scrolling heavy.
            Text(model.logLines.suffix(60).joined(separator: "\n"))
                .font(Blade.font(Blade.Size.note * scale)).foregroundStyle(Blade.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        } side: {}
    }

    @Environment(\.wordScale) private var scale

    /// They are measured anew right after every sign-in.
    private func old(_ ms: Double?) -> String? { ms != nil && !model.phase.isReady ? OldReading.words : nil }

    private func heading(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Blade.rule.frame(height: 1)
            Words(text, Blade.Size.row, .medium, Blade.ink)
        }
        .accessibilityAddTraits(.isHeader)
    }
}
