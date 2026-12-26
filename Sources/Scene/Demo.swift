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

struct DemoView: View {
    private let demo: Demo
    private let engine = SceneEngine()

    init(_ demo: Demo) {
        self.demo = demo
        switch demo {
        case .bike, .full: break
        case .power: engine.go(.power)
        case .battery: engine.go(.battery)
        case .controller: engine.go(.controller)
        case .apart: engine.setApart(true)
        case .opening04: play(0.4)
        case .opening08: play(0.8)
        }
    }

    var body: some View {
        SceneView(engine: engine, inputs: { inputs }, battery: { demo == .full ? 100 : 96 }, onEvent: { _ in },
                  paused: demo == .opening04 || demo == .opening08)
            .ignoresSafeArea()
            .background(.black)
    }

    /// 25.7 A at 49.6 V, as in the mockup's picture.
    private var inputs: SceneInputs {
        SceneInputs(watts: 1275, level: demo == .full ? 4 : 2, previewLevel: nil, tiltX: 0, tiltY: 0, reduceMotion: false)
    }

    /// Plays the opening up to a moment and leaves it there.
    private func play(_ seconds: Double) {
        engine.open()
        for _ in 0..<Int((seconds * 100).rounded()) { engine.step(0.01, inputs) }
    }
}
#endif
