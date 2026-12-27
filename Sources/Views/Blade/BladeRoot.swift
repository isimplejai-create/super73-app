import SwiftUI
import UIKit

/// The app: one living bike, and what it says, drawn around it. The drawing is made once and stays. Only the wheelie screen
/// takes it away.
struct BladeRoot: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var pit: Cockpit
    /// For a picture of something that moves.
    var isFrozen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The person's text size, for a size of 1.
    @ScaledMetric(relativeTo: .body) private var wordScale = 1.0
    @State private var showsPicker = false
    @State private var hint: String?

    /// The riding screen never covers the wheelie screen. The model says no by itself; this is the second lock.
    private var isRiding: Bool { model.isRiding && pit.cover != .wheelie }
    private var level: Int { model.currentAssist ?? 0 }
    private var accent: Color { Blade.accent(pit.handLevel ?? level) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if pit.cover == .wheelie {
                Covering(title: "Back to the bike", onBack: leaveCover) { WheelieView() }.transition(.identity)
            } else {
                // The fades are in here, so they cannot reach the change to and from the wheelie screen.
                ZStack { bike }
                    .animation(Blade.Motion.calm, value: isRiding)
                    .animation(Blade.Motion.swap, value: pit.cover)
                    .transition(.identity)
            }
        }
        // In one frame, also inside somebody else's animation: STOP is there at once, and the drawing gone.
        .transaction(value: pit.cover == .wheelie) {
            $0.animation = nil
            $0.disablesAnimations = true
        }
        .sheet(isPresented: $showsPicker) { DevicePickerView() }
        .onChange(of: scenePhase) { _, phase in
            pit.isAwake = phase == .active
            model.scenePhaseChanged(phase)
        }
        .onChange(of: pit.cover) { _, cover in model.isWheelieOpen = cover == .wheelie }
        .onChange(of: model.wheelieSnap.mode.isActive) { _, active in pit.feels = !active }
        .onChange(of: model.isRiding) { _, riding in
            guard riding && pit.cover != .wheelie else { return }
            // Everything falls away, so that the bike is there when the ride ends.
            showsPicker = false
            pit.skipOpening()
            pit.stopTilt()
            if pit.cover != nil { pit.uncover() }
        }
    }

    @ViewBuilder
    private var bike: some View {
        GeometryReader { space in
            let safe = space.safeAreaInsets
            stage(BladeLayout(width: space.size.width, height: space.size.height + safe.top + safe.bottom,
                              top: safe.top, bottom: safe.bottom))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        }
        // A keyboard in a covering screen must not squeeze the bike.
        .ignoresSafeArea(.keyboard)
        if let cover = pit.cover {
            Covering(title: "Back to the bike", onBack: leaveCover) {
                if cover == .rides { RideLogView() } else { SettingsView() }
            }
            .transition(.opacity)
        }
        if isRiding { RidingView().transition(.opacity) }
    }

    private func leaveCover() {
        // STOP is on the wheelie screen, so the assist never runs without it.
        if pit.cover == .wheelie { model.wheelie.leaveScreen() }
        pit.uncover()
    }

    // MARK: - The bike and what is around it

    private func stage(_ layout: BladeLayout) -> some View {
        let column = TextFit.needsColumn(scale: wordScale)
        return ZStack {
            SceneView(engine: pit.engine,
                      inputs: { pit.inputs(watts: model.reading?.watts, level: level, reduceMotion: reduceMotion,
                                          isCovered: isRiding) },
                      battery: { model.liveBatteryPct },
                      onEvent: { pit.happened($0) },
                      // Only where nothing of it can be seen: a paused drawing keeps its last picture.
                      paused: isRiding || pit.cover != nil || isFrozen)
                .accessibilityHidden(true)
            SceneMarks(pit: pit, layout: layout, accent: accent, isCovered: isRiding || pit.cover != nil)
            if pit.isOpen {
                Group {
                    if column { ColumnVeil(layout: layout) }
                    Ruler(layout: layout, place: pit.place, accent: accent, power: pit.isApart ? nil : model.power,
                          isLive: model.hasRecentPower && !isRiding && pit.cover == nil, clock: model.clock,
                          onGo: { pit.show($0) })
                    place(layout, column: column)
                    if !column { apartButton.pinned(layout.width - Blade.margin, layout.stageTop + 30, .trailing) }
                    if pit.place != .bike {
                        Blade.veil.frame(height: layout.height - layout.levelY + 38).padding(.top, layout.levelY - 38)
                            .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
                    }
                    LevelCaliper(pit: pit, layout: layout, level: model.currentAssist, offReason: levelOff,
                                 refusals: model.notices.count, isCovered: isRiding || pit.cover != nil, clock: model.clock,
                                 levelNow: { model.currentAssist }, onStep: { if pit.cover == nil { model.stepAssist(up: $0) } }, hint: $hint)
                    if !column { LevelLine(hint: hint, notice: model.notices.shown, offReason: levelOff, layout: layout) { model.putNoticeAway() } }
                }
                .environment(\.wordScale, TextFit.scale(wordScale, atMost: column ? 2.4 : 1.12))
                .transition(.opacity)
            }
        }
        .animation(Blade.Motion.swap, value: pit.isOpen)
        .task(id: hint) {
            guard hint == "+4 needs a press and hold" else { return }
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { hint = nil }
        }
    }

    @ViewBuilder
    private func place(_ layout: BladeLayout, column: Bool) -> some View {
        let line = ColumnEnd(hint: hint, notice: model.notices.words, offReason: levelOff)
        Group {
            switch pit.place {
            case .power:
                PowerPlace(layout: layout, accent: accent, column: column, end: line, apart: apartButton)
            case .battery:
                BatteryPlace(layout: layout, column: column, end: line, apart: apartButton)
            default:
                BikePlace(pit: pit, layout: layout, accent: accent, column: column, end: line, apart: apartButton,
                          onChoose: { showsPicker = true })
            }
        }
        .transition(.opacity)
        .animation(Blade.Motion.swap, value: pit.place)
    }

    private var apartButton: ApartButton {
        ApartButton(isApart: pit.isApart) { pit.toggleApart() }
    }

    /// Why the level control does nothing.
    private var levelOff: String? {
        if model.wheelieSnap.mode.isActive { return "The wheelie assist has the level now." }
        if let build = model.blockedBuild { return "Controls are off: display build \(build), not 221122." }
        if !model.phase.isReady { return "No level without a connection." }
        if model.currentAssist == nil { return "No level read yet." }
        return nil
    }
}

extension AppModel {
    /// The display's build, if the app must not send anything to it.
    var blockedBuild: String? { firmwareRevision.flatMap { $0 == "221122" ? nil : $0 } }
}

struct ApartButton: View {
    let isApart: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Words(isApart ? "Put together" : "Take apart", Blade.Size.action, .medium, Blade.ink)
        }
        .buttonStyle(EngravedStyle())
    }
}

/// A screen from build 8 over everything, on black, with the way back above it.
struct Covering<Content: View>: View {
    let title: String
    let onBack: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onBack) { Words(title, Blade.Size.action, .medium, Blade.ink) }
                .buttonStyle(EngravedStyle())
                .padding(.horizontal, Blade.margin)
            content
        }
        .background(Color.black.ignoresSafeArea())
    }
}

// MARK: - The line above the caliper

/// What the level control has to say: that it wants to be held, what the bike answered, or why it is off.
struct LevelLine: View {
    let hint: String?
    let notice: String?
    let offReason: String?
    let layout: BladeLayout
    let onRead: () -> Void

    private var grid: ScreenGrid { ScreenGrid(layout, asksForLink: false) }

    var body: some View {
        ZStack {
            if let hint {
                Words(hint, Blade.Size.caption, .semiBold, Blade.ink)
                    .padding(.horizontal, 8).background(.black).pinned(layout.width / 2, grid.levelLine, .center)
            } else if let notice {
                NoticeButton(text: notice, height: layout.levelY - 34 - grid.rowRule, onRead: onRead)
                    .frame(height: layout.levelY - 34, alignment: .bottom)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else if let offReason {
                Words(offReason, Blade.Size.caption, .regular, Blade.muted).pinned(layout.width / 2, grid.levelLine, .center)
            }
        }
    }
}

private struct NoticeButton: View {
    let text: String
    /// At least up to the hairline of the row that it covers, so there are not two.
    let height: Double
    let onRead: () -> Void

    var body: some View {
        Button(action: onRead) {
            VStack(alignment: .leading, spacing: 4) {
                Blade.line.frame(height: 1)
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Words(text, Blade.Size.caption, .medium, Blade.ink)
                    Spacer(minLength: 0)
                    Words("OK", Blade.Size.caption, .semiBold, Blade.ink)
                }
                // Lines set close: on a small phone three of them just fit under the amps.
                .environment(\.wordsWrap, true)
            }
            .frame(minHeight: height, alignment: .top)
            .padding(.horizontal, Blade.margin)
            .background(.black)
        }
        .buttonStyle(EngravedStyle())
        .accessibilityHint("Puts the message away")
    }
}

/// The same words in the column that very large text gets.
struct ColumnEnd: View {
    let hint: String?
    let notice: String?
    let offReason: String?

    var body: some View {
        if let text = hint ?? notice ?? offReason {
            VStack(alignment: .leading, spacing: 4) {
                Blade.line.frame(height: 1)
                Words(text, Blade.Size.caption, .medium, Blade.ink)
            }
        }
    }
}

// MARK: - The column

/// With very large text, everything a place says goes into one column left of the ruler, which scrolls.
struct Column<Content: View>: View {
    let layout: BladeLayout
    let end: ColumnEnd
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            }
            .scrollIndicators(.visible)
            .mask {
                // Lines that go on below sink away instead of being cut in half.
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22)
                }
            }
            end
        }
        .environment(\.wordsWrap, true)
        .padding(.leading, Blade.margin)
        .padding(.trailing, layout.width - layout.rulerX + 10)
        .padding(.top, layout.stageTop)
        .frame(height: layout.levelY - 42)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct ColumnVeil: View {
    let layout: BladeLayout

    var body: some View {
        Blade.veil
            .padding(.trailing, layout.width - layout.rulerX)
            .frame(height: layout.levelY - 38)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Lets the drawing of a part sink into the dark under the numbers, left of the ruler.
struct Settle: View {
    let layout: BladeLayout
    let from: Double

    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.7), location: 0.16)],
                       startPoint: .top, endPoint: .bottom)
            .frame(width: layout.rulerX - 12, height: layout.levelY - 38 - from)
            .padding(.top, from)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
