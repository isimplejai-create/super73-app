// Pictures for the build machine. This file is empty on a phone: the demo cannot be reached there.
#if targetEnvironment(simulator)
import SwiftUI

/// `-demo bike` on the command line shows only the drawing, with fixed readings (ci/demo_states.txt).
enum Demo: String {
    case bike, power, battery, controller, apart, opening04, opening08
    /// The highest level, and a number of three figures.
    case full

    static let asked = UserDefaults.standard.string(forKey: "demo").flatMap(Demo.init)
}

/// Shows a state, stops, and then writes the file that `-ready` names, so that ci/screens.sh knows when to look.
struct DemoView: View {
    private let demo: Demo
    private let engine = SceneEngine()
    private let frames = Frames()
    @State private var paused: Bool

    private final class Frames { var count = 0 }

    init(_ demo: Demo) {
        self.demo = demo
        let isOpening = demo == .opening04 || demo == .opening08
        _paused = State(initialValue: isOpening)
        switch demo {
        case .bike, .full: break
        case .power: engine.go(.power)
        case .battery: engine.go(.battery)
        case .controller: engine.go(.controller)
        case .apart: engine.setApart(true)
        case .opening04, .opening08: engine.open()
        }
        // The build machine's simulator is too slow to wait for a flight to end.
        let seconds = demo == .opening04 ? 0.4 : demo == .opening08 ? 0.8 : 4
        for _ in 0..<Int((seconds * 100).rounded()) { engine.step(0.01, inputs) }
    }

    var body: some View {
        SceneView(engine: engine, inputs: { count(); return inputs }, battery: { demo == .full ? 100 : 96 },
                  onEvent: { _ in }, paused: paused)
            .ignoresSafeArea()
            .background(.black)
    }

    /// 25.7 A at 49.6 V, as in the mockup's picture.
    private var inputs: SceneInputs {
        SceneInputs(watts: 1275, level: demo == .full ? 4 : 2, previewLevel: nil, tiltX: 0, tiltY: 0, reduceMotion: false)
    }

    /// Ten frames from the display link, or the one that a paused view draws.
    private func count() {
        frames.count += 1
        guard frames.count == (paused ? 1 : 10), let file = UserDefaults.standard.string(forKey: "ready") else { return }
        DispatchQueue.main.async { paused = true }
        report(to: file)
    }

    /// Frames are drawn while the app is still opening, or while the home screen is in front of it. Not ready until
    /// it has been the active app for a moment.
    private func report(to file: String, wasActive: Bool = false) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let isActive = UIApplication.shared.applicationState == .active
            guard isActive && wasActive else { return report(to: file, wasActive: isActive) }
            try? Data().write(to: URL(fileURLWithPath: file))
        }
    }
}
#endif
