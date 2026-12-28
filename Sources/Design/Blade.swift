import SwiftUI
import UIKit

/// The look, in one place: every colour, size, distance and spring of the screens. Nothing else defines one.
/// Colours come from Core as plain numbers, so that a test can check them.
enum Blade {
    // MARK: Colour

    static let ink = Color(BladeInk.ink)
    static let muted = Color(BladeInk.muted)
    static let white = Color(BladeInk.white)
    static let sun = Color(BladeInk.sun)
    static let line = Color(BladeInk.line)
    static let longMark = Color(BladeInk.longMark)
    static let mark = Color(BladeInk.mark)
    static let shortMark = Color(BladeInk.shortMark)
    static let rule = Color(BladeInk.rule)
    static let measure = Color(BladeInk.measure)
    static let measureEnd = Color(BladeInk.measureEnd)
    static let spark = Color(BladeInk.spark)
    /// Behind words that stand on the drawing.
    static let veil = Color.black.opacity(0.86)

    /// The one accent: the colour of the level in hand.
    static func accent(_ level: Int) -> Color { Color(accentInk(level)) }
    static func accentInk(_ level: Int) -> SIMD3<Float> { SceneEngine.levelColors[min(4, max(0, level))] }

    // MARK: Type

    enum Weight: String { case light = "Light", regular = "Regular", medium = "Medium", semiBold = "SemiBold" }

    /// Sizes are fixed here, because the screens scale words themselves (`\.wordScale`) and never the giant numbers.
    static func font(_ size: Double, _ weight: Weight = .regular) -> Font {
        .custom("SairaExtraCondensed-" + weight.rawValue, fixedSize: size)
    }

    enum Size {
        /// Notes that say what a number is worth. The smallest text there is.
        static let note = 15.0
        static let mark = 15.0
        static let caption = 17.0
        static let place = 18.0
        static let row = 20.0
        static let action = 20.0
        static let value = 25.0
        static let level = 23.0
        /// Over a page.
        static let title = 34.0
        /// Minus and plus.
        static let sign = 30.0
        static let levelNow = 32.0
        static let unit = 38.0
        /// A sentence where a number would be.
        static let phrase = ScreenGrid.phrase
        /// The label above a value in the row under the bike, and the words of the chart.
        static let cell = 16.0
        static let chart = 16.0
        /// A, W and V.
        static let series = 26.0
        /// "no reading" where the speed would be.
        static let silence = 28.0
        /// The big number in the column that very large text gets. It does not grow.
        static let columnNumber = 120.0
        // The riding page. Its numbers are as large as RoadGrid finds room for.
        static let roadUnit = 30.0
        static let roadCaption = 17.0
        static let roadNote = 18.0
        static let roadBefore = RoadGrid.beforeSize
        static let roadHold = 20.0
        /// The next turn: how far, and where.
        static let turnFar = 40.0, turnWords = 28.0
        /// A picked place.
        static let sheetTitle = 26.0, sheetInfo = 18.0, sheetAct = 22.0
        static let limitTitle = 22.0
        static let limitAmps = 34.0
        static let limitStep = 30.0
    }

    /// The map of the riding page.
    enum Road {
        // Widths of lines, in points.
        static let path = 5.0, edge = 8.0, rails = 11.0, betweenRails = 8.0
        /// The bike on the map.
        static let mark = 46.0
        /// A picked place, and a point of a past ride.
        static let pin = 48.0, dot = 18.0
        /// Along the bottom of the map: Apple's logo and the Legal link. Nothing that has to be seen is put there.
        static let legal = RoadGrid.legalHeight
        /// Around Apple's logo and the Legal link.
        static let mapMargins = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)

        static func groundTile() -> Data {
            UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256)).pngData { tile in
                ui(BladeInk.mapPlain).setFill()
                tile.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            }
        }
    }

    /// The same colours for what is not SwiftUI.
    static func ui(_ c: SIMD3<Float>) -> UIColor { UIColor(red: Double(c.x), green: Double(c.y), blue: Double(c.z), alpha: 1) }

    /// How wide words are on this phone. ScreenGrid asks before it makes room for them.
    static func width(_ text: String, _ size: Double, _ weight: Weight = .regular) -> Double {
        guard let font = UIFont(name: "SairaExtraCondensed-" + weight.rawValue, size: size) else { return 0 }
        return Double((text as NSString).size(withAttributes: [.font: font]).width)
    }

    // MARK: Distance

    /// From the edge of the screen to words and lines.
    static let margin = ScreenGrid.margin
    /// Between the content and the ruler.
    static let gutter = 14.0
    /// The least size of anything that takes a touch.
    static let touch = 44.0

    // MARK: Motion

    /// Movements are nil with Reduce Motion, so nobody who uses one can forget to ask. Short fades stay.
    @MainActor
    enum Motion {
        static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

        /// The caliper and the marker on the ruler (dirs.js, `cp` and `nx`).
        static var jaws: Animation? { moving(.interpolatingSpring(stiffness: 210, damping: 20)) }
        static var marker: Animation? { moving(.interpolatingSpring(stiffness: 240, damping: 24)) }
        /// The ruler is drawn from the ground up.
        static var draw: Animation? { moving(.easeInOut(duration: 0.7)) }
        /// Words make room for others.
        static var shift: Animation? { moving(.easeOut(duration: 0.2)) }

        static func wheel(fromRight place: Int) -> Animation? {
            moving(.interpolatingSpring(stiffness: DigitRoll.stiffness(fromRight: place), damping: DigitRoll.damping))
        }

        // Fades.
        static let swap = Animation.easeOut(duration: 0.2)
        static let calm = Animation.easeOut(duration: 0.3)

        private static func moving(_ animation: Animation) -> Animation? { isReduced ? nil : animation }
    }
}

extension Color {
    init(_ c: SIMD3<Float>) {
        self.init(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z), opacity: 1)
    }
}

// MARK: - Words

private struct WordScaleKey: EnvironmentKey { static let defaultValue = 1.0 }
private struct WordsWrapKey: EnvironmentKey { static let defaultValue = false }
private struct DrawLimitKey: EnvironmentKey { static let defaultValue = DrawLimit() }

extension EnvironmentValues {
    /// How much larger than designed words are, from the text size the person has set.
    var wordScale: Double {
        get { self[WordScaleKey.self] }
        set { self[WordScaleKey.self] = newValue }
    }

    /// Words take as many lines as they need: in the column of very large text, and in sentences.
    var wordsWrap: Bool {
        get { self[WordsWrapKey.self] }
        set { self[WordsWrapKey.self] = newValue }
    }

    /// How much of its movement the app shows, from how warm the phone is.
    var drawLimit: DrawLimit {
        get { self[DrawLimitKey.self] }
        set { self[DrawLimitKey.self] = newValue }
    }
}

/// A piece of text in the one font, as large as the person wants it.
struct Words: View {
    @Environment(\.wordScale) private var scale
    @Environment(\.wordsWrap) private var wraps
    let text: String
    var size = Blade.Size.caption
    var weight = Blade.Weight.regular
    var color = Blade.muted

    init(_ text: String, _ size: Double = Blade.Size.caption, _ weight: Blade.Weight = .regular, _ color: Color = Blade.muted) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
    }

    var body: some View {
        if wraps {
            LineFlow(size: size * scale) {
                ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { Text(String($0.element)) }
            }
            .font(Blade.font(size * scale, weight)).foregroundStyle(color)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
        } else {
            Text(text).font(Blade.font(size * scale, weight)).foregroundStyle(color)
        }
    }
}

/// Sets words in lines as close as this font looks right. Its own line height is 1.57 of its size, which pulls a sentence
/// apart, and SwiftUI can only add to it.
struct LineFlow: Layout {
    let size: Double

    private var line: Double { size * LineBreaks.step }
    /// The first baseline, from the top.
    private var rise: Double { size * 0.92 }

    private func broken(at width: Double, _ words: Subviews) -> [[(index: Int, x: Double, width: Double)]] {
        LineBreaks.lines(words.map { Double($0.sizeThatFits(.unspecified).width) }, space: size * LineBreaks.space, width: width)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = broken(at: proposal.width.map { Double($0) } ?? .infinity, subviews)
        let width = rows.map { $0.last.map { $0.x + $0.width } ?? 0 }.max() ?? 0
        return CGSize(width: width, height: line * Double(rows.count))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, row) in broken(at: Double(bounds.width) + 0.5, subviews).enumerated() {
            for word in row {
                let up = Double(subviews[word.index].dimensions(in: .unspecified)[.firstTextBaseline])
                let at = CGPoint(x: Double(bounds.minX) + word.x, y: Double(bounds.minY) + rise + line * Double(i) - up)
                subviews[word.index].place(at: at, proposal: .unspecified)
            }
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
                           cache: inout ()) -> CGFloat? {
        guide == .firstTextBaseline ? CGFloat(Double(bounds.minY) + rise) : nil
    }
}

// MARK: - Placing

extension View {
    /// Puts the first line's baseline at `y` and the given edge at `x`, in points from the top left of the screen:
    /// the same numbers the drawing uses.
    func pinned(_ x: Double, _ y: Double, _ edge: HorizontalAlignment = .leading) -> some View {
        Color.clear.overlay(alignment: .topLeading) {
            fixedSize()
                .alignmentGuide(.leading) { $0[edge] - x }
                .alignmentGuide(.top) { $0[.firstTextBaseline] - y }
        }
    }

    /// The same for text that may take more lines, within a width.
    func pinned(_ x: Double, _ y: Double, width: Double) -> some View {
        Color.clear.overlay(alignment: .topLeading) {
            fixedSize(horizontal: false, vertical: true)
                .frame(width: max(1, width), alignment: .leading)
                .alignmentGuide(.leading) { _ in -x }
                .alignmentGuide(.top) { $0[.firstTextBaseline] - y }
        }
    }
}

/// Milled into the panel: words that act, with room for a finger, and no box.
struct EngravedStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    /// Where the words stand in a touch area that is wider than they are.
    var alignment = Alignment.leading
    /// Less than a finger's width only where a neighbour has the other half.
    var height = Blade.touch
    /// False for a control that also tells a state: that stays readable when it cannot be used.
    var dims = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!isEnabled && dims ? 0.45 : configuration.isPressed ? 0.55 : 1)
            .frame(minWidth: Blade.touch, minHeight: height, alignment: alignment)
            .contentShape(Rectangle())
    }
}

/// A label, a hairline and a value, like an entry on a data plate.
struct Entry: View {
    @Environment(\.wordScale) private var scale
    @Environment(\.wordsWrap) private var wraps
    let label: String
    let value: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Very large text puts the value on a line of its own.
            if scale > TextFit.mostBeside {
                name
                number
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    name.fixedSize()
                    Blade.rule.frame(minWidth: 8, maxWidth: .infinity, minHeight: 1, maxHeight: 1)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 5 }
                    // Where words may take more lines, a long value does so instead of running off the screen.
                    number.fixedSize(horizontal: !wraps, vertical: true).layoutPriority(1)
                }
            }
            if let note { Words(note, Blade.Size.note) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(note.map { "\(label), \($0)" } ?? label)
        .accessibilityValue(value)
    }

    private var name: some View { Words(label, Blade.Size.row) }
    private var number: some View { Words(value, Blade.Size.row, .medium, Blade.ink) }
}

extension View {
    /// Fills a part of the riding page.
    func filling(_ a: RoadArea, alignment: Alignment = .center) -> some View {
        frame(width: max(0, a.width), height: max(0, a.height), alignment: alignment).position(x: (a.left + a.right) / 2, y: (a.top + a.bottom) / 2)
    }
}

/// Points at what it belongs to, like the marker on the ruler.
struct Pointer: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.minX, y: r.maxY)])
            p.closeSubpath()
        }
    }
}
