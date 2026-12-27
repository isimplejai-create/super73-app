import Foundation
import UIKit

/// Asks the phone how warm it is and whether it saves power, and passes on what the drawing may do. The rule is in
/// `DrawKeeper`, where Linux can test it.
@MainActor
final class PhoneWatch {
    private var keeper = DrawKeeper()
    private var again: DispatchWorkItem?
    var limit: DrawLimit { keeper.limit }
    var onChange: (DrawLimit) -> Void = { _ in }

    init() {
        // iOS tells about the temperature only after somebody has asked for it once.
        look()
        // Both can come on any thread. After a time in the background the last one may have been missed.
        for name in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange,
                     UIApplication.willEnterForegroundNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
        }
    }

    private func look() {
        let before = keeper.limit, phone = ProcessInfo.processInfo
        keeper.hear(Self.heat(phone.thermalState), isLowPower: phone.isLowPowerModeEnabled, at: RideClock.now)
        if keeper.limit != before { onChange(keeper.limit) }
        again?.cancel()
        again = nil
        guard let due = keeper.due else { return }
        let look = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.look() } }
        again = look
        // A little late, so that the half minute is over by then.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, due - RideClock.now) + 0.1, execute: look)
    }

    private static func heat(_ state: ProcessInfo.ThermalState) -> PhoneHeat {
        switch state {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        // A state that iOS has added since. More than warm is the likely meaning.
        @unknown default: return .serious
        }
    }
}
