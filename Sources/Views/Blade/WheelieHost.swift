import SwiftUI
import UIKit

/// Build 8's wheelie screen, unchanged, alone on black. Above it is a plain way back, and nothing is ever over it. It
/// comes and goes at once: no fade and no movement, so STOP is there from the first moment to the last.
struct WheelieHost: View {
    /// The bike has firmware r350, so arming takes an amp limit away.
    let hasAmpLimit: Bool
    let onBack: () -> Void
    /// As in BladeRoot.
    @ScaledMetric(relativeTo: .body) private var hundred = 100.0

    private var largest: DynamicTypeSize {
        switch TextFit.wheelieText(height: UIScreen.main.bounds.height) {
        case .usual: return .large
        case .xxxLarge: return .xxxLarge
        case .accessibility1: return .accessibility1
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onBack) { Words("Back to the bike", Blade.Size.action, .medium, Blade.ink) }
                .buttonStyle(EngravedStyle())
                .padding(.horizontal, Blade.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Over the free end of this row, so nothing below it moves by a point.
                .overlay(alignment: .trailing) {
                    if hasAmpLimit {
                        Words(AmpLimit.armed, Blade.Size.note, .medium, Blade.ink).padding(.trailing, Blade.margin).allowsHitTesting(false)
                    }
                }
                .environment(\.wordScale, TextFit.scale(hundred / 100, atMost: largest == .large ? 1 : 1.4))
            WheelieView()
        }
        // Larger, STOP might not be whole after a fault. The screen's own height, so nothing has to be measured around STOP.
        .dynamicTypeSize(...largest)
        .background(Color.black.ignoresSafeArea())
    }
}
