import SwiftUI
import UIKit

/// Over 3 mph: speed, level, battery and a small amps number, white on black, for direct sun. No controls, no sound and
/// nothing that moves. The bike underneath is paused.
struct RidingView: View {
    @EnvironmentObject private var model: AppModel

    private var unit: SpeedUnit { model.settings.unit }
    private var level: Int? { model.currentAssist }

    var body: some View {
        GeometryReader { space in
            let safe = space.safeAreaInsets
            screen(BladeLayout(width: space.size.width, height: space.size.height + safe.top + safe.bottom,
                               top: safe.top, bottom: safe.bottom))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        // Everything under it is out of reach.
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Riding")
        .accessibilityValue(spoken)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func screen(_ layout: BladeLayout) -> some View {
        let g = RidingGrid(layout, slots: TextFit.slots(speed ?? "", atLeast: 2)), edge = Blade.margin + 4
        return ZStack {
            if let speed {
                RollingNumber(text: speed, size: g.speedSize, weight: .semiBold, color: Blade.white, rolls: false)
                    .pinned(layout.width / 2, g.speed, .center)
            } else {
                Text("no reading").font(Blade.font(84, .medium)).foregroundStyle(Blade.sun)
                    .pinned(layout.width / 2, g.speed - 90, .center)
            }
            small(speedNote, 28).pinned(layout.width / 2, g.unit, .center)
            Text(level.map(assistLabel) ?? "--").font(Blade.font(g.pairSize, .semiBold))
                .foregroundStyle(level.map(Blade.accent) ?? Blade.sun)
                .pinned(edge, g.pair)
            small(level == nil ? "Level, no reading" : "Level", 20).pinned(edge, g.pairCaption)
            Text(model.liveBatteryPct.map { "\($0)%" } ?? "--").font(Blade.font(g.pairSize, .semiBold))
                .foregroundStyle(model.liveBatteryPct == nil ? Blade.sun : Blade.white)
                .pinned(layout.width - edge, g.pair, .trailing)
            small(model.liveBatteryPct == nil ? "Battery, no reading" : "Battery, unverified", 20)
                .pinned(layout.width - edge, g.pairCaption, .trailing)
            Text(amps).font(Blade.font(34, .semiBold)).foregroundStyle(Blade.white)
                .pinned(layout.width / 2, g.amps, .center)
        }
    }

    private func small(_ text: String, _ size: Double) -> some View {
        Text(text).font(Blade.font(size, .medium)).foregroundStyle(Blade.sun)
    }

    private var speed: String? { model.speed.map { String(Int(unit.speed(kmh: $0.kmh).rounded())) } }
    private var speedNote: String {
        model.speed?.source == .display ? "\(unit.label), from the display, unverified" : unit.label
    }
    private var amps: String { model.reading.map(PowerSeries.amps.full) ?? "no amps reading" }
    private var spoken: String {
        "\(speed.map { "\($0) \(speedNote)" } ?? "No speed reading"), level \(level.map(assistLabel) ?? "not read"), "
            + "battery \(model.liveBatteryPct.map { "\($0) percent, unverified" } ?? "not read"), \(amps)"
    }
}
