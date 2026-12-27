import Accessibility
import SwiftUI

/// The three buttons for the park lock and the 20 mph cap, what has to be true for them, how a code gets on, and how it
/// ended. Nothing here sends anything from a tap: each button has to be held, like +4 on the caliper.
struct LockControls: View {
    @ObservedObject var lock: LockRunner
    /// The level the bike reports.
    let level: Int?
    @Environment(\.wordScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let progress = lock.progress {
                running(progress)
            } else {
                if let report = lock.report {
                    ended(report)
                    Blade.rule.frame(height: 1)
                }
                conditions
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(LockCode.Goal.allCases, id: \.self) { goal in
                        HoldAct(name: goal.name, path: goal.path, isOn: lock.blocks.isEmpty) {
                            if !lock.start(goal) { Feel.refused() }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: lock.report) { old, new in
            // A late answer only changes the words.
            guard let new, old == nil else { return }
            if new.stop == nil { Feel.lock() } else { Feel.refused() }
            AccessibilityNotification.Announcement(([new.title] + new.lines).joined(separator: " ")).post()
        }
        .onChange(of: lock.progress?.words) { _, words in
            if let words { AccessibilityNotification.Announcement(words).post() }
        }
    }

    /// A press there ends the code, and could turn it into another one.
    private static let handsOff = "Do not touch the display's buttons while it runs."

    // MARK: Before

    private var conditions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Words("Throttle closed, pedals still, bike standing.", Blade.Size.row, .medium, Blade.ink)
            if lock.blocks.isEmpty {
                Words("The app cannot see the throttle or the pedals, so check them. Then hold a button until it clicks, and let go.")
                Words(Self.handsOff)
            } else {
                Words("Not possible now:")
                ForEach(lock.blocks, id: \.words) { block in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Pointer().fill(Blade.ink).frame(width: 7 * scale, height: 9 * scale)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 * scale }
                        Words(block.words, Blade.Size.caption, .medium, Blade.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: During

    private func running(_ progress: LockCode.Progress) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // The bike's own report. It does not run ahead of it.
            Text(level.map(assistLabel) ?? "no reading")
                .font(Blade.font(Blade.Size.columnNumber, .medium).monospacedDigit()).foregroundStyle(Blade.accent(level ?? 0))
                .frame(height: 104, alignment: .center)
                .accessibilityLabel("Level the bike reports")
            Words("Level the bike reports", Blade.Size.note)
            Words(progress.words, Blade.Size.row, .medium, Blade.ink).padding(.top, 14)
            Words(Self.handsOff).padding(.top, 10)
        }
    }

    // MARK: After

    private func ended(_ report: LockCode.Report) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Words(report.title, Blade.Size.value, .medium, Blade.ink)
            ForEach(report.lines, id: \.self) { Words($0, Blade.Size.place, .regular, Blade.ink) }
            if let now = report.now(level: level) { Words(now, Blade.Size.place, .semiBold, Blade.ink) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Stands under the page while a code runs. It does not scroll, so it is always there and never moves, at any size of text.
struct LockCancel: View {
    @ObservedObject var lock: LockRunner

    var body: some View {
        if let progress = lock.progress {
            Button { lock.stop(.cancelled) } label: {
                VStack(spacing: 0) {
                    Blade.line.frame(height: 1)
                    // On the way down there is nothing left to cancel.
                    Words("Cancel", Blade.Size.value, .medium, Blade.ink).opacity(progress.canCancel ? 1 : 0)
                        .frame(maxWidth: .infinity, minHeight: 88)
                }
            }
            .buttonStyle(EngravedStyle(alignment: .center))
            .disabled(!progress.canCancel)
            .accessibilityHidden(!progress.canCancel)
            .padding(.horizontal, Blade.margin)
            .background(Color.black.ignoresSafeArea())
        }
    }
}

/// Words that act when they are held for 0.7 s and let go: the rule, the marks and the click of +4 on the caliper.
private struct HoldAct: View {
    let name: String
    /// What it sends.
    let path: String
    let isOn: Bool
    let onHeld: () -> Void

    /// The caliper's own rule, on its step from +3 to +4.
    @State private var rule = SlideRule()
    @State private var isHeld = false
    @State private var isFull = false
    @State private var wasShort = false
    private static let below = 3, full = 4

    private var hint: String {
        if isHeld { return rule.holdProgress >= 1 ? "Let go to send" : "Keep holding" }
        return wasShort ? "Needs a press and hold" : path
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            HoldJaws(isHeld: isHeld, hold: rule.holdProgress, color: isHeld ? Blade.accent(Self.full) : Blade.measureEnd)
                .frame(width: 44, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Words(name, Blade.Size.value, .medium, Blade.ink)
                    .overlay(alignment: .leadingFirstTextBaseline) {
                        Blade.line.frame(height: 1).alignmentGuide(.firstTextBaseline) { $0[.top] - 5 }
                    }
                Words(hint, Blade.Size.caption, isHeld || wasShort ? .semiBold : .regular, isHeld || wasShort ? Blade.ink : Blade.muted)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 58)
        .opacity(isOn ? 1 : 0.45)
        .overlay { GeometryReader { space in pad(space.size.width) } }
        .background { if isHeld { ticker } }
        .onChange(of: isOn) { _, on in if !on { letGo() } }
        .onDisappear { letGo() }
        .task(id: wasShort) {
            guard wasShort else { return }
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { wasShort = false }
        }
    }

    private func pad(_ width: Double) -> some View {
        TouchPad { touch in
            switch touch {
            case .down:
                guard isOn else { return }
                rule.begin(level: Self.below)
                rule.drag(to: Double(Self.full))
                (isHeld, isFull, wasShort) = (true, false, false)
            case let .moved(x):
                // Off the button it does not count, and letting go there sends nothing. Up and down belongs to the page.
                guard isHeld else { return }
                rule.drag(to: Double(x > -16 && x < width + 16 ? Self.full : Self.below))
            case .up:
                guard isHeld else { return }
                let end = isOn ? rule.end(level: Self.below) : .none
                letGo()
                switch end {
                case .up: onHeld()
                case .needsHold:
                    wasShort = true
                    Feel.click()
                case .none, .down: break
                }
            case .taken: letGo()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(isOn ? path : "Not possible now")
        .accessibilityHint("Double tap and hold until it clicks, then let go.")
        .accessibilityAddTraits(.isButton)
        // A double tap must not send anything.
        .accessibilityAction {
            AccessibilityNotification.Announcement(isOn ? "Double tap and hold until it clicks, then let go." : "Not possible now.").post()
        }
    }

    /// Time only counts while a finger is down.
    private var ticker: some View {
        TimelineView(.animation) { time in
            Color.clear.onChange(of: time.date) { old, new in
                rule.tick(new.timeIntervalSince(old))
                if rule.holdProgress >= 1 && !isFull { Feel.lock() }
                isFull = rule.holdProgress >= 1
            }
        }
        .accessibilityHidden(true)
    }

    private func letGo() {
        rule.cancel()
        isHeld = false
    }
}

/// The caliper's jaws, standing for "hold me": they open under a finger and fill from below.
private struct HoldJaws: View {
    let isHeld: Bool
    let hold: Double
    let color: Color

    var body: some View {
        Canvas { canvas, size in
            let y = Double(size.height) - 3, middle = Double(size.width) / 2, open = isHeld ? 7.0 : 4
            canvas.stroke(line(0, y, Double(size.width), y), with: .color(Blade.line), lineWidth: 1)
            for side in [-1.0, 1] {
                let jaw = Path { p in
                    p.addLines(Jaws.outline.map { CGPoint(x: middle + side * (open + $0.0), y: y + $0.1) })
                    p.closeSubpath()
                }
                canvas.fill(jaw, with: .color(color))
            }
            if hold > 0 {
                let height = 24 * hold
                canvas.fill(Path(CGRect(x: middle - open + 1, y: y - 2 - height, width: open * 2 - 2, height: height)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}
