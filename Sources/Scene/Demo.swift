// Pictures for the build machine. This file is empty on a phone: the demo cannot be reached there.
#if targetEnvironment(simulator)
import SwiftUI

/// `-demo bike` on the command line shows the real screens with fixed readings (ci/demo_states.txt). The clock stands
/// still, and nothing is sent, read or looked for.
enum Demo: String {
    case bike, plus4, power, battery, apart, opening
    case disconnected, connecting, noReading, lowBattery, charging, riding, under
    case link, locationOff
    /// A long answer from the bike.
    case notice
    /// Build 8's screens, over the bike.
    case controller, rides, wheelie
    /// The wheelie screen itself, with ARM and STOP, and a connection that failed with a long reason from iOS.
    case wheelieMain, failed

    static let asked = UserDefaults.standard.string(forKey: "demo").flatMap(Demo.init)

    /// Where the clock stands: the latest reading is 25.7 A at 49.27 V, as in the mockup's picture.
    private static let now = 117.6

    func fill(_ model: AppModel) {
        let silence = self == .noReading ? 5.0 : 0
        var time = 0.0
        model.clock = { time }
        model.settings.acknowledgedR341 = self == .wheelieMain
        guard self != .disconnected && self != .connecting && self != .locationOff && self != .failed else {
            time = Self.now
            model.rememberedName = "RX display"
            model.handle(.phase(self == .disconnected ? .idle : self != .failed ? .connecting
                : .failed("Service discovery failed: The connection has timed out unexpectedly.")))
            if self != .locationOff { model.heardGPS(mps: 0) }
            if self == .locationOff { model.locationStatus = .denied }
            return
        }
        model.rememberedName = "RX display"
        model.handle(.phase(.ready))
        model.handle(.firmwareRevision("221122"))
        model.handle(.record(.versions(controller: 346, bms: 0), raw: []))
        for (t, mV, mA) in Self.recording {
            time = t
            // A hole of 6 s, to see the line end and begin again.
            if self == .noReading && t > 84 && t < 89 { continue }
            var given = mA
            if self == .under && t > 113 { given = 0 }
            if self == .charging { given = t > 70 ? -2100 : 0 }
            model.handle(.record(.unknown(id: 0x0401), raw: Self.record(0x0401, mV, -given)))
        }
        time = Self.now + silence
        if self != .noReading {
            let percent = self == .lowBattery ? 12 : self == .charging ? 71 : 96
            model.handle(.record(.battery(percent: percent), raw: []))
            model.handle(.record(.range(km: self == .lowBattery ? 6 : 50), raw: []))
        }
        let level = self == .plus4 || self == .riding ? 4 : self == .lowBattery ? 3 : self == .charging ? 0 : 2
        model.handle(.control(ControlState(light: self == .lowBattery, assist: level, mode: 1)))
        let mps = self == .riding ? 12.4 : self == .bike || self == .plus4 ? 1.2 : 0
        model.handle(.record(.speed(kmh: mps * 3.6 + 0.2), raw: []))
        model.heardGPS(mps: mps)
        if self != .under && self != .noReading {
            model.energy.wh = [0, 40, 60, 60, 80]
            model.energy.mi = [0, 2.6, 2.7, 2.2, 2.1]
        } else {
            model.energy = EnergyEstimator()
        }
        model.currentTrip = nil
        if self == .lowBattery {
            model.currentTrip = Trip(start: Date(timeIntervalSinceNow: -768), meters: 5310, maxSpeedMps: 12, socStart: 99, socEnd: 96)
        }
        if self == .notice {
            model.handle(.notice("The bike has not confirmed the new assist level. The assist buttons stay off until it answers. "
                + "To get them back sooner, tap Disconnect, then Reconnect."))
        }
    }

    var place: Place {
        switch self {
        case .power, .noReading, .under: return .power
        case .battery, .charging: return .battery
        case .controller: return .controller
        case .rides: return .rides
        case .wheelie, .wheelieMain: return .wheelie
        default: return .bike
        }
    }

    private static func record(_ id: UInt16, _ a: Int, _ b: Int) -> [UInt8] {
        [UInt8(id >> 8), UInt8(id & 255)] + [a, b].flatMap { v in (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
    }

    /// Seconds, millivolts and milliamps given: the recording that the mockup plays.
    private static let recording: [(Double, Int, Int)] = [
        (28.17, 48830, 33200), (29.33, 46900, 46300), (30.5, 47550, 41700), (31.67, 48400, 33200),
        (32.83, 48830, 28600), (34, 49050, 26800), (35.17, 52260, 500), (36.33, 52460, 5000), (37.5, 48690, 28400),
        (38.67, 47410, 41900), (39.83, 48270, 34400), (41, 48610, 25400), (42.17, 52210, 400), (43.33, 52380, 300),
        (44.5, 52490, 0), (45.67, 52550, 0), (46.83, 52600, 0), (48, 52640, 0), (49.17, 52290, 6700),
        (50.33, 52600, 0), (51.5, 48840, 34400), (52.67, 47240, 44200), (53.83, 46340, 52900), (55, 48660, 30300),
        (56.17, 51950, 500), (57.5, 52300, 400), (58.67, 52440, 0), (59.83, 52510, 0), (61, 52550, 0),
        (62.17, 52600, 0), (63.33, 49120, 28200), (64.5, 47180, 47000), (65.67, 48410, 32600),
        (66.83, 47240, 43600), (68, 47240, 43600), (69.17, 48420, 34100), (70.33, 47380, 41400),
        (71.5, 48070, 34300), (72.67, 50840, 18500), (73.83, 52000, 400), (75, 52120, 0), (76.17, 52240, 0),
        (77.33, 52330, 0), (78.5, 52400, 0), (79.67, 52450, 0), (80.83, 52480, 0), (82, 52510, 0),
        (83.17, 52230, 3500), (84.33, 52160, 4200), (85.5, 52000, 5300), (86.67, 51880, 6600),
        (87.83, 51780, 7600), (89, 51320, 10900), (90.17, 51160, 12800), (91.33, 50750, 15400),
        (92.5, 50120, 20100), (93.67, 49410, 26000), (94.83, 52290, 600), (96, 49540, 25400), (97.17, 52360, 400),
        (98.33, 52460, 0), (99.5, 52530, 0), (100.67, 52560, 0), (101.83, 48020, 43100), (103, 46770, 48100),
        (104.17, 46670, 49500), (105.33, 48460, 31200), (106.5, 47360, 43000), (107.67, 47990, 36100),
        (108.83, 51900, 400), (110, 51900, 400), (111.17, 52090, 300), (112.33, 52200, 0), (113.5, 52280, 0),
        (114.67, 52320, 0), (116, 47200, 49500), (117.17, 49270, 25700),
    ]
}

/// Shows a state, waits until it has been on the screen for a moment, and then writes the file that `-ready` names, so
/// that ci/screens.sh knows when to look.
struct DemoView: View {
    let demo: Demo
    @ObservedObject var model: AppModel
    let pit: Cockpit
    @State private var isFilled = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if isFilled {
                BladeRoot(pit: pit, isFrozen: demo == .opening).environmentObject(model)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            demo.fill(model)
            pit.showsLink = demo == .link
            if demo != .opening {
                pit.skipOpening()
                if demo.place != .bike { pit.go(demo.place) }
                if demo == .apart { pit.toggleApart() }
            }
            // The build machine's simulator is too slow to wait for a flight to end.
            for _ in 0..<(demo == .opening ? 80 : 400) {
                pit.engine.step(0.01, SceneInputs(watts: 1275, level: 2, previewLevel: nil, tiltX: 0, tiltY: 0, reduceMotion: false))
            }
            isFilled = true
            if let file = UserDefaults.standard.string(forKey: "ready") { report(to: file) }
        }
    }

    /// Frames are drawn while the app is still opening, or while the home screen is in front of it. Not ready until
    /// it has been the active app for a few seconds.
    private func report(to file: String, active: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let isActive = UIApplication.shared.applicationState == .active
            guard isActive && active >= 5 else { return report(to: file, active: isActive ? active + 1 : 0) }
            try? Data().write(to: URL(fileURLWithPath: file))
        }
    }
}
#endif
