import SwiftUI

/// Build 8's wheelie screen, unchanged, alone on black. Above it is a plain way back, and nothing is ever over it. It
/// comes and goes at once: no fade and no movement, so STOP is there from the first moment to the last.
struct WheelieHost: View {
    let onBack: () -> Void
    /// As in BladeRoot.
    @ScaledMetric(relativeTo: .body) private var hundred = 100.0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onBack) { Words("Back to the bike", Blade.Size.action, .medium, Blade.ink) }
                .buttonStyle(EngravedStyle())
                .padding(.horizontal, Blade.margin)
                .environment(\.wordScale, TextFit.scale(hundred / 100, atMost: 1.4))
            WheelieView()
        }
        // The way back and the title leave 559 points on a 375 x 667 phone. The bar with STOP is tallest after a fault: 459 at
        // this size, 120 of them STOP. One size larger it needs up to 577, and STOP might not be whole.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background(Color.black.ignoresSafeArea())
    }
}
