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
    /// The person's text size, for a size of 100. It comes in whole pixels, so for a size of 1 it would stay 1.
    @ScaledMetric(relativeTo: .body) private var hundred = 100.0
    private var wordScale: Double { hundred / 100 }
    @State private var hint: String?

    /// The riding page never covers the wheelie screen. The model says no by itself; this is the second lock.
    private var isRoad: Bool { model.road.isOpen && pit.here.hasScene }
    private var level: Int { model.currentAssist ?? 0 }
    private var accent: Color { Blade.accent(pit.handLevel ?? level) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if !pit.here.hasScene {
                WheelieHost(hasAmpLimit: AmpLimit.step(version: model.controllerVersionRaw.map(Int.init)) != nil, onBack: leaveWheelie).transition(.identity)
            } else {
                // The fades are in here, so they cannot reach the change to and from the wheelie screen.
                ZStack { bike }
                    .environment(\.drawLimit, pit.limit)
                    .animation(Blade.Motion.calm, value: isRoad)
                    .animation(Blade.Motion.swap, value: pit.here.page)
                    .transition(.identity)
            }
        }
        // In one frame, also inside somebody else's animation: STOP is there at once, and the drawing gone.
        .transaction(value: pit.here.hasScene) {
            $0.animation = nil
            $0.disablesAnimations = true
        }
        .onChange(of: scenePhase) { _, phase in
            pit.isAwake = phase == .active
            model.scenePhaseChanged(phase)
        }
        .onChange(of: pit.here.blocksRiding, initial: true) { _, blocks in model.isWheelieOpen = blocks }
        .onChange(of: model.wheelieSnap.mode.isActive) { _, active in pit.feels = !active }
        .onChange(of: model.road.isOpen) { _, isOpen in
            guard isOpen && pit.here.hasScene else { return }
            // Everything falls away, so that the bike is there when the page goes.
            pit.skipOpening()
            pit.stopTilt()
            pit.clear()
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
        // A keyboard on a page must not squeeze the bike.
        .ignoresSafeArea(.keyboard)
        .accessibilityHidden(isRoad || pit.here.page != nil)
        if let page = pit.here.page {
            PageHost(page: page, ride: pit.ride, accent: accent, onBack: { pit.closePage() })
                .environment(\.wordScale, TextFit.scale(wordScale, atMost: 2.4))
                .transition(.opacity)
        }
        if isRoad {
            RoadPage(way: model.way, accent: accent)
                .environment(\.wordScale, TextFit.scale(wordScale, atMost: 2.4))
                .transition(.opacity)
        }
    }

    private func go(_ place: Place) {
        // The code first goes down to level 0, which takes a few seconds at most.
        if place == .wheelie && model.isSendingCode { return Feel.refused() }
        pit.show(place)
    }

    private func openRoad() {
        Feel.tap()
        model.openRoad()
    }

    private func leaveWheelie() {
        // STOP is on the wheelie screen, so the assist never runs without it.
        model.wheelie.leaveScreen()
        pit.leaveWheelie()
    }

    // MARK: - The bike and what is around it

    private func stage(_ layout: BladeLayout) -> some View {
        let column = TextFit.needsColumn(scale: wordScale)
        return ZStack {
            SceneView(engine: pit.engine,
                      inputs: { pit.inputs(watts: model.reading?.watts, level: level, reduceMotion: reduceMotion,
                                          isCovered: isRoad) },
                      battery: { model.liveBatteryPct },
                      onEvent: { pit.happened($0) },
                      // Only where nothing of it can be seen: a paused drawing keeps its last picture.
                      paused: isRoad || pit.here.sceneRests || isFrozen,
                      limit: pit.limit)
                .accessibilityHidden(true)
            SceneMarks(pit: pit, layout: layout, accent: accent, isCovered: isRoad || pit.here.sceneRests)
            if pit.isOpen {
                Group {
                    if column { ColumnVeil(layout: layout) }
                    Ruler(layout: layout, place: pit.place, accent: accent, power: pit.isApart ? nil : model.power,
                          isLive: model.hasRecentPower && !isRoad && !pit.here.sceneRests, clock: model.clock,
                          onGo: go, onMap: openRoad)
                    place(layout, column: column)
                    if !column && pit.here.panel == nil { apartButton.pinned(layout.width - Blade.margin, layout.stageTop + 30, .trailing) }
                    if pit.place != .bike {
                        Blade.veil.frame(height: layout.height - layout.levelY + 38).padding(.top, layout.levelY - 38)
                            .frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
                    }
                    LevelCaliper(pit: pit, layout: layout, level: model.currentAssist, offReason: levelOff,
                                 refusals: model.notices.count, isCovered: isRoad || pit.here.sceneRests, clock: model.clock,
                                 levelNow: { model.currentAssist }, onStep: { if !pit.here.sceneRests { model.stepAssist(up: $0) } }, hint: $hint)
                    if !column { LevelLine(hint: hint, notice: model.notices.shown ?? endedNote, offReason: levelOff, layout: layout) {
                        if model.notices.shown != nil { model.putNoticeAway() } else { model.putEndedAway() }
                    } }
                }
                .environment(\.wordScale, TextFit.scale(wordScale, atMost: column ? 2.4 : TextFit.mostPlaced))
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
        let line = ColumnEnd(hint: hint, notice: model.notices.words ?? endedNote, offReason: levelOff)
        Group {
            switch pit.place {
            case .power:
                PowerPlace(layout: layout, accent: accent, column: column, end: line, apart: apartButton)
            case .battery:
                BatteryPlace(layout: layout, column: column, end: line, apart: apartButton)
            case .rides:
                RidesPlace(pit: pit, layout: layout, column: column, end: line, apart: apartButton)
            case .controller:
                ControllerPlace(pit: pit, layout: layout, accent: accent, column: column, end: line, apart: apartButton)
            case .bike, .wheelie:
                BikePlace(pit: pit, layout: layout, accent: accent, column: column, end: line, apart: apartButton,
                          onChoose: { pit.open(.connect) })
            }
        }
        .transition(.opacity)
        .animation(Blade.Motion.swap, value: pit.place)
    }

    private var apartButton: ApartButton {
        ApartButton(isApart: pit.isApart) { pit.toggleApart() }
    }

    /// At Rides, until somebody has read it: the last ride ended by itself. In the list it stands with that ride.
    private var endedNote: String? {
        pit.place == .rides && pit.here.panel == nil && model.endedByItself != nil && model.endedByItself == model.shownTrips.first?.id
            && model.currentTrip == nil ? ForgottenRide.words : nil
    }

    /// Why the level control does nothing.
    private var levelOff: String? {
        if model.wheelieSnap.mode.isActive { return "The wheelie assist has the level now." }
        if model.isSendingCode { return "Sending the lock code." }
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
            .modifier(SinkingEdge())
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
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.7), location: FactGrid.sinks)],
                       startPoint: .top, endPoint: .bottom)
            .frame(width: layout.rulerX - 12, height: layout.levelY - 38 - from)
            .padding(.top, from)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
