import Accessibility
import SwiftUI

/// The level control: a caliper whose jaws close on the level the bike reports. One slide moves one level, and it is sent
/// when the finger lifts. The step into +4 has to be held. While a finger holds the jaws, the lit number is the one they are at.
/// At all other times it is the level the bike reports, also while the jaws wait for its answer.
struct LevelCaliper: View {
    @ObservedObject var pit: Cockpit
    let layout: BladeLayout
    /// The level the bike reports. Nil when it has not said.
    let level: Int?
    /// Why the control does nothing. Nil when it works.
    let offReason: String?
    /// How many steps were refused so far. A number, because two refusals can have the same words.
    let refusals: Int
    /// The riding screen is over it: a slide that is under way ends, and sends nothing.
    let isCovered: Bool
    let clock: () -> Double
    /// The level the bike reports at this very moment, asked when the finger lifts.
    let levelNow: () -> Int?
    let onStep: (_ up: Bool) -> Void
    /// Words that go right above the caliper while it is held.
    @Binding var hint: String?

    @State private var rule = SlideRule()
    @State private var wait = LevelWait()
    @State private var isHeld = false
    /// The hold is complete, and the hand has been told.
    @State private var isFull = false
    @State private var asked = 0

    private var isOn: Bool { isLit && !isCovered }
    private var shown: Int { rule.jaws.map { Int($0.rounded()) } ?? level ?? 0 }
    private var isLit: Bool { offReason == nil && level != nil }
    private var accent: Color { isLit ? Blade.accent(shown) : Blade.line }

    /// Where a level is on the line.
    private func place(_ level: Double) -> Double { 34 + level * (layout.width - 68) / 4 }
    private func position(_ x: Double) -> Double { (x - 34) / (layout.width - 68) * 4 }

    var body: some View {
        ZStack {
            scale
            numbers
            if level != nil {
                let at = rule.jaws ?? Double(wait.jaws(level: level, now: clock()) ?? 0)
                Jaws(at: at, target: at, isHeld: isHeld, hold: rule.holdProgress, accent: accent, layout: layout)
                    .animation(Blade.Motion.jaws, value: at)
                    .allowsHitTesting(false)
                    // Asks again when a step that the bike never answered is over.
                    .id("jaws").task(id: asked) {
                        guard asked > 0 else { return }
                        try? await Task.sleep(for: .seconds(LevelWait.longest))
                        // Cancelled means that a newer step is waiting now.
                        if !Task.isCancelled { wait.refused() }
                    }
            }
            pad
            if isHeld { ticker }
        }
        .onChange(of: level) { _, new in
            if let new {
                rule.sync(level: new)
                // Nothing shakes on the riding screen, not even the answer to a step from just before.
                if wait.reported(new) && !isCovered { Feel.lock() }
            } else { rule.cancel(); wait.refused() }
            letGoIfOver()
        }
        .onChange(of: refusals) { _, _ in
            wait.refused()
            if !isCovered { Feel.refused() }
        }
        .onChange(of: isOn) { _, on in if !on { rule.cancel(); letGoIfOver() } }
        .onChange(of: isCovered) { _, covered in if covered { rule.cancel(); letGoIfOver() } }
        .onDisappear { rule.cancel(); letGoIfOver() }
    }

    // MARK: Drawing

    private var scale: some View {
        Canvas { canvas, size in
            let y = layout.levelY
            canvas.stroke(line(Blade.margin, y, layout.width - Blade.margin, y), with: .color(Blade.line), lineWidth: 1)
            for i in 0...40 {
                let x = place(Double(i) / 10)
                canvas.stroke(line(x, y, x, y - (i % 10 == 0 ? 12 : i % 5 == 0 ? 7 : 4)),
                              with: .color(i % 10 == 0 ? Blade.measureEnd : Blade.mark), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var numbers: some View {
        ForEach(0..<5, id: \.self) { i in
            let isNow = i == shown && level != nil
            Text(assistLabel(i))
                .font(Blade.font(isNow ? Blade.Size.levelNow : Blade.Size.level, isNow ? .semiBold : .regular))
                .foregroundStyle(isNow ? (isLit ? accent : Blade.ink) : Blade.muted)
                .pinned(place(Double(i)), layout.levelY + 34, .center)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Touch

    /// No large content viewer here: it takes the finger away after a moment, and +4 has to be held.
    private var pad: some View {
        TouchPad { touch in
            switch touch {
            case let .down(x):
                guard isOn, let level else { return }
                wait.refused()
                rule.begin(level: level)
                rule.drag(to: position(x))
                isHeld = true
                isFull = false
                follow()
            case let .moved(x):
                guard isHeld else { return }
                rule.drag(to: position(x))
                follow()
            case .up:
                guard isHeld else { return }
                finish()
            case .taken:
                rule.cancel()
                letGoIfOver()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Assist level")
        .accessibilityValue(level.map { offReason == nil ? assistLabel($0) : "\(assistLabel($0)). \(offReason ?? "")" }
                            ?? offReason ?? "No reading")
        .accessibilityHint("Slide one level at a time. +4 needs a press and hold.")
        // A double tap must not send anything: it says how the control works.
        .accessibilityAction {
            AccessibilityNotification.Announcement(offReason ?? "Swipe up or down with one finger to change the level by one. "
                + "+4 needs a press and hold.").post()
        }
        .accessibilityAdjustableAction { direction in step(up: direction == .increment) }
        // From above the jaws to the safe area: the strip below belongs to the system.
        .frame(height: 100)
        .padding(.top, layout.levelY - 50)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// VoiceOver's step. It cannot hold, so it never goes into +4.
    private func step(up: Bool) {
        guard isOn, let level else {
            AccessibilityNotification.Announcement(offReason ?? "No level read yet.").post()
            return
        }
        if up && level == 3 {
            AccessibilityNotification.Announcement("For +4, double tap and hold, slide to +4 on the right, and keep holding.").post()
            return
        }
        guard up ? level < 4 : level > 0 else { return }
        send(up: up, from: level)
    }

    /// Time only counts while a finger is down.
    private var ticker: some View {
        TimelineView(.animation) { time in
            Color.clear.onChange(of: time.date) { old, new in
                rule.tick(new.timeIntervalSince(old))
                if rule.holdProgress >= 1 && !isFull { Feel.lock() }
                isFull = rule.holdProgress >= 1
                follow()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func follow() {
        pit.hold(rule.jaws)
        let wantsHold = level == 3 && (rule.jaws ?? 0) > 3.5
        let words = wantsHold ? (rule.holdProgress >= 1 ? "Let go for +4" : "Keep holding for +4") : nil
        if hint != words { hint = words }
    }

    private func finish() {
        let level = levelNow()
        let end = rule.end(level: level ?? -1)
        isHeld = false
        pit.hold(nil)
        hint = nil
        guard isOn, let level else { return }
        switch end {
        case .none: break
        case .up: send(up: true, from: level)
        case .down: send(up: false, from: level)
        case .needsHold:
            hint = "+4 needs a press and hold"
            Feel.click()
        }
    }

    private func send(up: Bool, from level: Int) {
        wait.ask(level + (up ? 1 : -1), from: level, now: clock())
        asked += 1
        Feel.click()
        onStep(up)
    }

    private func letGoIfOver() {
        guard rule.jaws == nil, isHeld else { return }
        isHeld = false
        pit.hold(nil)
        hint = nil
    }
}

/// The two jaws. They open while they travel and while they are held.
private struct Jaws: View, Animatable {
    var at: Double
    let target: Double
    let isHeld: Bool
    let hold: Double
    let accent: Color
    let layout: BladeLayout

    /// The right jaw, from its inner edge and the line.
    private static let outline: [(Double, Double)] = [(0, -2), (0, -26), (4, -31), (14, -31), (14, -24), (5, -20), (5, -2)]

    var animatableData: Double {
        get { at }
        set { at = newValue }
    }

    var body: some View {
        Canvas { canvas, _ in
            let y = layout.levelY, middle = 34 + at * (layout.width - 68) / 4
            let open = 6 + min(14, abs(at - target) * 24) + (isHeld ? 6 : 0)
            for side in [-1.0, 1] {
                let a = middle + side * open
                let jaw = Path { p in
                    p.addLines(Self.outline.map { CGPoint(x: a + side * $0.0, y: y + $0.1) })
                    p.closeSubpath()
                }
                canvas.fill(jaw, with: .color(accent))
            }
            if hold > 0 {
                let height = 24 * hold
                canvas.fill(Path(CGRect(x: middle - open + 1, y: y - 2 - height, width: open * 2 - 2, height: height)),
                            with: .color(accent))
            }
        }
        .accessibilityHidden(true)
    }
}
