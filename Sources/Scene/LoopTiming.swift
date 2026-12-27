// A check for the build machine. This file is empty on a phone.
#if targetEnvironment(simulator)
import Foundation

/// How evenly a loop like the wheelie assist's sends, with the wheelie screen open, and while the bike is drawn at full
/// speed. The app never does the second: the drawing is gone while the assist can run. It is the worst case.
/// The numbers are those of a shared, virtual Mac, so they only show a loop that is held up badly. A phone is different.
enum LoopTiming {
    /// Pictures handed to the GPU, counted by Renderer on the main thread.
    static var frames = 0
    private static let seconds = 20.0

    /// Nil when something did not run. Begins on the wheelie screen.
    @MainActor
    static func run(_ pit: Cockpit) async -> String? {
        guard !pit.here.hasScene, let flat = await measure("Wheelie screen, no drawing", moving: nil) else { return nil }
        pit.leaveWheelie()
        try? await Task.sleep(for: .seconds(2))
        guard pit.here.hasScene else { return nil }

        // A finger on the bike that never rests keeps the drawing at its full rate.
        let engine = pit.engine, y = engine.layout.centerY
        func touch(_ phase: SceneTouch.Phase, _ t: Double) {
            _ = engine.touch(SceneTouch(phase: phase, id: 1, x: 80 + 60 * sin(3 * t), y: y))
        }
        touch(.began, 0)
        let before = frames
        let drawn = await measure("Bike, drawing at full speed", moving: { touch(.moved, $0) })
        touch(.cancelled, 0)
        guard let drawn, frames > before else { return nil }
        return "Loop timing over \(Int(seconds)) s each, debug build in the simulator. The next send is due when 50 ms are over, and that is looked at every 10 ms, so 50 to 60 ms is on time.\n\(flat)\n\(drawn)\n"
    }

    @MainActor
    private static func measure(_ name: String, moving: (@MainActor (_ t: Double) -> Void)?) async -> String? {
        let loop = SendLoop(), firstFrame = frames, began = ProcessInfo.processInfo.systemUptime
        func gone() -> Double { ProcessInfo.processInfo.systemUptime - began }
        loop.start()
        if let moving {
            while gone() < seconds {
                moving(gone())
                try? await Task.sleep(for: .milliseconds(8))
            }
        } else {
            try? await Task.sleep(for: .seconds(seconds))
        }
        let rate = Double(frames - firstFrame) / gone()
        guard let gaps = GapStats(sends: loop.stop()) else { return nil }
        return name + String(format: ": median %.1f ms, 99th percentile %.1f ms, worst %.1f ms, over 100 ms: %d, over 250 ms: %d, sends: %d, frames: %.1f a second",
                             gaps.median, gaps.p99, gaps.worst, gaps.over(100), gaps.over(250), gaps.sends, rate)
    }
}

/// The timer of WheelieController and the queue of BikeLink, with the controller's own rule for when a write is due. Nothing
/// is sent: each write counts as answered at once, so only the timer is measured.
private final class SendLoop {
    private let queue = DispatchQueue(label: "super73.timing", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    // Only on `queue`.
    private var sender = CodeSender()
    private var sends: [Double] = []

    func start() {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now() + .milliseconds(10), repeating: .milliseconds(10), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime * 1000
        guard sender.next(level: 4, now: now) != nil else { return }
        sender.acknowledged()
        sends.append(now)
    }

    func stop() -> [Double] {
        timer?.cancel()
        timer = nil
        return queue.sync { sends }
    }
}
#endif
