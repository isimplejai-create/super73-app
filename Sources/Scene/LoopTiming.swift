// A check for the build machine. This file is empty on a phone.
#if targetEnvironment(simulator)
import CoreLocation
import Foundation

/// How evenly a loop like the wheelie assist's sends: with the wheelie screen open, while the bike is drawn at full speed, and on
/// the riding page with its map and a running ride. The app never does the last two, because the assist runs only on the wheelie
/// screen. But Bluetooth has the same queue there, and what it hears waits for the main thread, so that is measured too.
/// The numbers are those of a shared, virtual Mac, so they only show a loop that is held up badly. A phone is different.
enum LoopTiming {
    /// Pictures handed to the GPU, counted by Renderer on the main thread.
    static var frames = 0
    private static let seconds = 20.0

    /// Nil when something did not run. Begins on the wheelie screen.
    @MainActor
    static func run(_ pit: Cockpit, _ model: AppModel) async -> String? {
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
        let map = await withMap(model)
        return "Loop timing over \(Int(seconds)) s each, debug build in the simulator. The next send is due when 50 ms are over, and that is looked at every 10 ms, so 50 to 60 ms is on time. With each send, something goes to the main thread, as every reading of the bike does.\n\(flat)\n\(drawn)\n\(map)\n"
    }

    /// A ride along the made-up road, with a place each second and a battery reading each 1.2 s, through the app's own code: the page
    /// opens by itself, the path grows and is recorded.
    @MainActor
    private static func withMap(_ model: AppModel) async -> String {
        let name = "Riding page, map open, ride running", manager = CLLocationManager()
        var next = (place: 0.0, reading: 0.0), count = 0
        func ride(_ t: Double) {
            if t >= next.place {
                next.place = t + 1
                let spot = Demo.onTheRoad(300 + 12.4 * t)
                model.locationManager(manager, didUpdateLocations: [
                    CLLocation(coordinate: .init(latitude: spot.lat, longitude: spot.lon), altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                               course: Demo.course, speed: 12.4, timestamp: Date())])
            }
            if t >= next.reading {
                next.reading = t + 1.2
                count += 1
                model.handle(.record(.unknown(id: 0x0401), raw: Demo.reading(count)))
            }
        }
        // The demo's clock stood still. From here on it runs, and never back: a speed from before would be the newer one.
        let stood = model.clock(), began = ProcessInfo.processInfo.systemUptime
        func gone() -> Double { ProcessInfo.processInfo.systemUptime - began }
        model.clock = { stood + ProcessInfo.processInfo.systemUptime - began }
        model.startTrip()
        defer {
            model.endTrip()
            if let made = model.trips.first?.id { model.deleteTrip(made) }
            model.emptyBin()
        }
        while gone() < 40 && !(model.road.isOpen && MapProof.isDrawn && gone() > 5) {
            ride(gone())
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard model.road.isOpen else { return "\(name): not measured, because the page did not open." }
        let isDrawn = MapProof.isDrawn, points = model.path.runs.reduce(0) { $0 + $1.spots.count }
        let line = await measure(name, every: 100, moving: { _ in ride(gone()) }) ?? "\(name): nothing was sent"
        let more = model.path.runs.reduce(0) { $0 + $1.spots.count } - points
        return line + ", the path grew by \(more) places" + (isDrawn ? "" : ". MapKit did not say in 40 s that its ground was drawn")
            + (model.road.isOpen ? "" : ". The page closed meanwhile, so this is worth nothing")
    }

    /// `every`: milliseconds between two calls of `moving`.
    @MainActor
    private static func measure(_ name: String, every: Int = 8, moving: (@MainActor (_ t: Double) -> Void)?) async -> String? {
        let loop = SendLoop(), firstFrame = frames, began = ProcessInfo.processInfo.systemUptime
        func gone() -> Double { ProcessInfo.processInfo.systemUptime - began }
        loop.start()
        if let moving {
            while gone() < seconds {
                moving(gone())
                try? await Task.sleep(for: .milliseconds(every))
            }
        } else {
            try? await Task.sleep(for: .seconds(seconds))
        }
        let rate = Double(frames - firstFrame) / gone()
        guard let gaps = GapStats(sends: loop.stop()), let waits = GapStats(waits: loop.waits) else { return nil }
        return name + String(format: ": median %.1f ms, 99th percentile %.1f ms, worst %.1f ms, over 100 ms: %d, over 250 ms: %d, sends: %d; main thread after median %.1f ms, 99th percentile %.1f ms, worst %.1f ms; frames of the bike: %.1f a second",
                             gaps.median, gaps.p99, gaps.worst, gaps.over(100), gaps.over(250), gaps.sends, waits.median, waits.p99, waits.worst, rate)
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
    /// Only on the main thread: how long each one waited for it. Milliseconds.
    private(set) var waits: [Double] = []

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
        DispatchQueue.main.async { [weak self] in self?.waits.append(ProcessInfo.processInfo.systemUptime * 1000 - now) }
    }

    func stop() -> [Double] {
        timer?.cancel()
        timer = nil
        return queue.sync { sends }
    }
}
#endif
