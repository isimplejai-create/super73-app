import SwiftUI

/// Build 8's wheelie screen, unchanged, alone on black. Above it is a plain way back, and nothing is ever over it. It
/// comes and goes at once: no fade and no movement, so STOP is there from the first moment to the last.
struct WheelieHost: View {
    let onBack: () -> Void
    @ScaledMetric(relativeTo: .body) private var wordScale = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onBack) { Words("Back to the bike", Blade.Size.action, .medium, Blade.ink) }
                .buttonStyle(EngravedStyle())
                .padding(.horizontal, Blade.margin)
                .environment(\.wordScale, TextFit.scale(wordScale, atMost: 1.4))
            WheelieView()
        }
        // Larger than this, the words above STOP while armed push it off the small phone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Color.black.ignoresSafeArea())
    }
}
