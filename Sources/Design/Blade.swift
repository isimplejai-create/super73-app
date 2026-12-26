import SwiftUI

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
    static func accent(_ level: Int) -> Color {
        Color(SceneEngine.levelColors[min(4, max(0, level))])
    }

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
        static let levelNow = 32.0
        static let unit = 38.0
        /// A sentence where a number would be.
        static let phrase = 46.0
    }

    // MARK: Distance

    /// From the edge of the screen to words and lines.
    static let margin = 18.0
    /// Between the content and the ruler.
    static let gutter = 14.0
    /// The least size of anything that takes a touch.
    static let touch = 44.0

    // MARK: Motion

    enum Motion {
        /// The caliper and the marker on the ruler (dirs.js, `cp` and `nx`).
        static let jaws = Animation.interpolatingSpring(stiffness: 210, damping: 20)
        static let marker = Animation.interpolatingSpring(stiffness: 240, damping: 24)
        static let swap = Animation.easeOut(duration: 0.2)
        static let calm = Animation.easeOut(duration: 0.3)
        static let draw = Animation.easeInOut(duration: 0.7)

        static func wheel(fromRight place: Int) -> Animation {
            .interpolatingSpring(stiffness: DigitRoll.stiffness(fromRight: place), damping: DigitRoll.damping)
        }
    }
}

extension Color {
    init(_ c: SIMD3<Float>) {
        self.init(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z), opacity: 1)
    }
}

// MARK: - Words

private struct WordScaleKey: EnvironmentKey { static let defaultValue = 1.0 }

extension EnvironmentValues {
    /// How much larger than designed words are, from the text size the person has set.
    var wordScale: Double {
        get { self[WordScaleKey.self] }
        set { self[WordScaleKey.self] = newValue }
    }
}

/// A piece of text in the one font, as large as the person wants it.
struct Words: View {
    @Environment(\.wordScale) private var scale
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
        Text(text).font(Blade.font(size * scale, weight)).foregroundStyle(color)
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

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.55 : 1)
            .frame(minWidth: Blade.touch, minHeight: Blade.touch)
            .contentShape(Rectangle())
    }
}

/// A label, a hairline and a value, like an entry on a data plate.
struct Entry: View {
    @Environment(\.wordScale) private var scale
    let label: String
    let value: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Very large text puts the value on a line of its own.
            if scale > 1.4 {
                name
                number
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    name.fixedSize()
                    Blade.rule.frame(height: 1).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 5 }
                    number.fixedSize()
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
