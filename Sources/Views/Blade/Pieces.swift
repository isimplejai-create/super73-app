import SwiftUI
import UIKit

// What Rides, Controller and the pages are put together from.

/// Words that do something, with a line under them.
struct Act: View {
    let text: String
    let action: () -> Void

    init(_ text: String, action: @escaping () -> Void) {
        self.text = text
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Words(text, Blade.Size.action, .medium, Blade.ink)
                .overlay(alignment: .leadingFirstTextBaseline) {
                    Blade.line.frame(height: 1).alignmentGuide(.firstTextBaseline) { $0[.top] - 5 }
                }
        }
        .buttonStyle(EngravedStyle())
    }
}

/// Actions beside each other, or below each other when very large text needs the width.
struct Acts<Content: View>: View {
    @Environment(\.wordScale) private var scale
    @ViewBuilder let content: Content

    var body: some View {
        let layout = scale > TextFit.mostBeside ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 20))
        layout { content }
    }
}

/// An entry that leads to a page: the marker of the ruler stands at its end.
struct Door: View {
    @Environment(\.wordScale) private var scale
    let label: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Entry(label: label, value: value)
                Pointer().fill(Blade.ink).frame(width: 7 * scale, height: 9 * scale)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 * scale }
            }
        }
        .buttonStyle(EngravedStyle())
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// A name that somebody else gave. It breaks anywhere, because it can be one long word.
struct Name: View {
    @Environment(\.wordScale) private var scale
    let text: String

    var body: some View {
        Text(text).font(Blade.font(Blade.Size.row * scale, .medium)).foregroundStyle(Blade.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One of a few: the chosen one has the accent and a line under it.
struct Pick: View {
    let text: String
    let isPicked: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button {
            action()
            Feel.click()
        } label: {
            Words(text, Blade.Size.row, isPicked ? .semiBold : .regular, isPicked ? accent : Blade.muted)
                .overlay(alignment: .centerFirstTextBaseline) {
                    if isPicked { accent.frame(height: 2).alignmentGuide(.firstTextBaseline) { $0[.top] - 5 } }
                }
        }
        .buttonStyle(EngravedStyle(alignment: .center))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// A switch as a bolt in its slot, with its state in words.
struct BoltStyle: ToggleStyle {
    @Environment(\.wordScale) private var scale
    @Environment(\.isEnabled) private var isEnabled
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        return Button {
            configuration.isOn.toggle()
            Feel.click()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Words(isOn ? "On" : "Off", Blade.Size.row, .medium, isOn ? Blade.ink : Blade.muted).fixedSize()
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Rectangle().strokeBorder(isOn && isEnabled ? accent : Blade.line, lineWidth: 1)
                    (isOn && isEnabled ? accent : Blade.line).frame(width: 14 * scale).padding(3)
                }
                .frame(width: 38 * scale, height: 18 * scale)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                .animation(Blade.Motion.jaws, value: isOn)
            }
        }
        .buttonStyle(EngravedStyle())
    }
}

/// A number with one step down and one step up.
struct StepEntry: View {
    let label: String
    let value: String
    let canGoDown: Bool
    let canGoUp: Bool
    let onStep: (_ up: Bool) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Entry(label: label, value: value)
            button("\u{2212}", up: false, isOn: canGoDown)
            button("+", up: true, isOn: canGoUp)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            let up = direction == .increment
            if up ? canGoUp : canGoDown { onStep(up) }
        }
    }

    private func button(_ sign: String, up: Bool, isOn: Bool) -> some View {
        Button {
            onStep(up)
            Feel.click()
        } label: { Words(sign, Blade.Size.sign, .medium, Blade.ink) }
            .buttonStyle(EngravedStyle(alignment: .center))
            .disabled(!isOn)
    }
}

/// The way back, above a list or a page.
struct BackButton: View {
    @Environment(\.wordScale) private var scale
    let text: String
    let onBack: () -> Void

    var body: some View {
        Button(action: onBack) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Pointer().fill(Blade.ink).frame(width: 7 * scale, height: 9 * scale).rotationEffect(.degrees(180))
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 * scale }
                Words(text, Blade.Size.action, .medium, Blade.ink)
            }
        }
        .buttonStyle(EngravedStyle())
        // Above a list the words name the place.
        .accessibilityLabel(text == "Back" ? text : "Back, \(text)")
    }
}

// MARK: - A place with one large number

struct Fact {
    var caption = ""
    /// Goes on wheels. Nil shows `phrase` in its place.
    var number: String?
    var unit = ""
    var phrase = "no reading"
    var rows: [(label: String, value: String)] = []
    /// Under the third row: what the numbers are worth.
    var note: String?
    /// In place of the rows.
    var message: String?
    /// Under the fourth line.
    var lastNote: String?
}

/// Under the drawing of a part: its number, three lines about it, a fourth one apart from them, and what to do there.
struct FactView<Last: View, Actions: View>: View {
    let fact: Fact
    let layout: BladeLayout
    let column: Bool
    let end: ColumnEnd
    let apart: ApartButton
    @ViewBuilder let last: Last
    @ViewBuilder let actions: Actions

    var body: some View {
        if column { stacked } else { placed(FactGrid(layout)) }
    }

    private func placed(_ g: FactGrid) -> some View {
        let caption = fact.number == nil ? g.phraseCaption : g.caption
        let width = layout.rulerX - Blade.gutter - Blade.margin
        return ZStack {
            Settle(layout: layout, from: g.sinking(to: caption))
            // On a small phone the tyre's outline goes through here.
            Words(fact.caption, Blade.Size.row).background(Blade.veil).pinned(Blade.margin, caption).allowsHitTesting(false)
            big(g.size(of: fact.number ?? "", room: width, unit: fact.unit.isEmpty ? 0 : Blade.width(fact.unit, Blade.Size.unit)))
                .pinned(Blade.margin - 1, g.big).allowsHitTesting(false)
            if let message = fact.message {
                Words(message, Blade.Size.caption).environment(\.wordsWrap, true)
                    .pinned(Blade.margin, g.row(0), width: width).allowsHitTesting(false)
            }
            ForEach(Array(fact.rows.enumerated()), id: \.offset) { i, row in
                Entry(label: row.label, value: row.value).pinned(Blade.margin, g.row(i), width: width).allowsHitTesting(false)
            }
            if let note = fact.note {
                Words(note, Blade.Size.note).lineLimit(1).minimumScaleFactor(0.85)
                    .pinned(Blade.margin, g.note, width: width).allowsHitTesting(false)
            }
            last.pinned(Blade.margin, g.last, width: width)
            if let note = fact.lastNote { Words(note, Blade.Size.note).pinned(Blade.margin, g.lastNote).allowsHitTesting(false) }
            HStack(alignment: .firstTextBaseline, spacing: FactGrid.between) { actions }.pinned(Blade.margin, g.actions)
        }
    }

    private func big(_ size: Double) -> some View {
        Group {
            if let number = fact.number {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    RollingNumber(text: number, size: size)
                    if !fact.unit.isEmpty { Text(fact.unit).font(Blade.font(Blade.Size.unit)).foregroundStyle(Blade.muted) }
                }
            } else {
                Text(fact.phrase).font(Blade.font(Blade.Size.phrase, .medium)).foregroundStyle(Blade.ink)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fact.caption)
        .accessibilityValue(fact.number.map { "\($0) \(fact.unit)" } ?? fact.phrase)
    }

    private var stacked: some View {
        Column(layout: layout, end: end) {
            if !fact.caption.isEmpty { Words(fact.caption, Blade.Size.row) }
            big(fact.unit.isEmpty ? Blade.Size.columnNumber : 96)
            if let message = fact.message { Words(message) }
            ForEach(Array(fact.rows.enumerated()), id: \.offset) { i, row in Entry(label: row.label, value: row.value) }
            if let note = fact.note { Words(note, Blade.Size.note) }
            last
            if let note = fact.lastNote { Words(note, Blade.Size.note) }
            actions
            apart
        }
    }
}

// MARK: - A list over the drawing

/// Left of the ruler, over a dark veil. The drawing goes on behind it, and the ruler and the level control stay free.
struct PanelView<Content: View, Foot: View>: View {
    let title: String
    let layout: BladeLayout
    let end: ColumnEnd
    let onBack: () -> Void
    @ViewBuilder let content: Content
    /// Stays at the bottom while the list scrolls.
    @ViewBuilder let foot: Foot

    var body: some View {
        ZStack {
            // It also keeps touches from the drawing that can hardly be seen.
            Blade.veil.contentShape(Rectangle()).onTapGesture {}
                .padding(.trailing, layout.width - layout.rulerX)
                .frame(height: layout.levelY - 38)
                .frame(maxHeight: .infinity, alignment: .top)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                BackButton(text: title, onBack: onBack)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
                .scrollIndicators(.visible)
                .modifier(SinkingEdge())
                foot
                end
            }
            .environment(\.wordsWrap, true)
            .padding(.leading, Blade.margin)
            .padding(.trailing, layout.width - layout.rulerX + Blade.gutter)
            .padding(.top, layout.stageTop)
            .frame(height: layout.levelY - 42)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityAction(.escape, onBack)
    }
}

/// Lines that go on below sink away instead of being cut in half.
struct SinkingEdge: ViewModifier {
    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22)
            }
        }
    }
}

// MARK: - Sharing

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }

    init?(csv: String, name: String) {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        guard (try? Data(csv.utf8).write(to: url, options: .atomic)) != nil else { return nil }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
