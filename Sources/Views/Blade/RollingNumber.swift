import SwiftUI
import UIKit

/// A number on wheels, like a machined counter: each digit lands a little after the one to its right. It rolls only when
/// the text changes, and the text is always a real reading. With Reduce Motion it is simply the new number.
struct RollingNumber: View {
    let text: String
    let size: Double
    var weight = Blade.Weight.medium
    var color = Blade.ink
    /// The riding screen has nothing that moves: there the new digit is simply there.
    var rolls = true

    var body: some View {
        let count = text.count
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            // A digit keeps its wheel by its place from the right, so 9 becoming 10 does not turn every wheel.
            ForEach(Array(text.enumerated()).map { Slot(place: count - $0.offset, character: $0.element) }) { slot in
                if let digit = slot.character.wholeNumberValue {
                    Wheel(digit: digit, place: slot.place, size: size, font: Blade.font(size, weight), color: color,
                          rolls: rolls)
                } else {
                    Text(String(slot.character)).font(Blade.font(size, weight)).foregroundStyle(color)
                        .frame(height: size * Self.window).fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .allowsHitTesting(false)
    }

    /// The window a digit is seen through, for a size of 1: from the line the digits stand on, up and down.
    fileprivate static let above = 0.80, window = 0.90
    /// From one digit on the wheel to the next.
    fileprivate static let step = 0.92

    private struct Slot: Identifiable {
        let place: Int
        let character: Character
        /// A point is not a digit that stopped being one.
        var id: Int { character.isNumber ? place : -place }
    }
}

private struct Wheel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let digit: Int
    let place: Int
    let size: Double
    let font: Font
    let color: Color
    let rolls: Bool
    @State private var turned: Double

    init(digit: Int, place: Int, size: Double, font: Font, color: Color, rolls: Bool) {
        self.digit = digit
        self.place = place
        self.size = size
        self.font = font
        self.color = color
        self.rolls = rolls
        _turned = State(initialValue: Double(digit))
    }

    var body: some View {
        WheelFace(at: turned, size: size, font: font, color: color)
            .onChange(of: digit) { _, new in
                let target = DigitRoll.target(from: turned, to: new)
                if reduceMotion || !rolls { turned = target } else {
                    withAnimation(Blade.Motion.wheel(fromRight: place)) { turned = target }
                }
            }
    }
}

/// SwiftUI calls this again for every step of the spring, and not at all once it rests.
private struct WheelFace: View, Animatable {
    var at: Double
    let size: Double
    let font: Font
    let color: Color

    var animatableData: Double {
        get { at }
        set { at = newValue }
    }

    var body: some View {
        let shown = DigitRoll.shown(at: at)
        Color.clear
            .frame(width: size * TextFit.digit, height: size * RollingNumber.window)
            .overlay(alignment: .top) { face(shown.upper, -shown.part) }
            .overlay(alignment: .top) { if shown.part > 0.004 { face(shown.lower, 1 - shown.part) } }
            .clipped()
            .alignmentGuide(.firstTextBaseline) { _ in size * RollingNumber.above }
    }

    private func face(_ digit: Int, _ steps: Double) -> some View {
        Text(String(digit)).font(font).foregroundStyle(color).fixedSize()
            .alignmentGuide(.top) { $0[.firstTextBaseline] - size * (RollingNumber.above + steps * RollingNumber.step) }
    }
}
