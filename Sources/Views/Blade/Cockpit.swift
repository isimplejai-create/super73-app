import CoreMotion
import SwiftUI
import UIKit

/// What the screens share with the drawing. Values that change with every frame are plain, so they do not make SwiftUI
/// work; only what changes now and then is published. Main thread only.
@MainActor
final class Cockpit: ObservableObject {
    let engine = SceneEngine()

    /// The place, and what lies over it.
    @Published private(set) var here = Whereabouts()
    var place: Place { here.place }
    @Published private(set) var isApart = false
    /// The opening is over: words and controls are there.
    @Published private(set) var isOpen = false
    /// Something on the drawing moves, so what is drawn over it has to follow.
    @Published private(set) var isMoving = true
    /// The level in hand while the jaws are held.
    @Published private(set) var handLevel: Int?
    /// The connection's own buttons are out, although it is connected.
    @Published var showsLink = false
    /// The ride whose page is open, or was last.
    @Published private(set) var ride: UUID?
    /// What the drawing may do while the phone is warm or saves power.
    @Published private(set) var limit = DrawLimit()

    /// Decorative ticks in the hand. Off while the assist runs.
    var feels = true
    /// The app is in front. Behind another one, nothing here needs the motion sensor.
    var isAwake = true { didSet { if !isAwake { tilt.stop() } } }
    private var jaws: Double?
    private var lastMoved = 0.0
    private var tilt = Tilt()
    private var ticks = TickPace()
    private let phone = PhoneWatch()

    init() {
        limit = phone.limit
        phone.onChange = { [weak self] in self?.limit = $0 }
        engine.open()
    }

    // MARK: - Going places

    func go(_ p: Place) {
        engine.go(p)
        arrive()
    }

    /// For a word on the ruler: it takes you there, and nowhere else if you are there.
    func show(_ p: Place) {
        if p != engine.place { engine.go(p) }
        arrive()
        Feel.tap()
    }

    func toggleApart() {
        engine.setApart(!engine.isApart)
        isApart = engine.isApart
        isMoving = true
    }

    /// Back from the wheelie screen.
    func leaveWheelie() {
        if engine.place != .bike { engine.go(.bike) }
        arrive()
    }

    /// Goes to the place of a list, and opens it.
    func openList(_ p: Panel) {
        if p.place != engine.place { engine.go(p.place) }
        arrive()
        move { $0.show(p) }
        Feel.tap()
    }

    func closePanel() {
        move { $0.closePanel() }
        Feel.tap()
    }

    func open(_ p: Page) {
        move { $0.open(p) }
        tilt.stop()
        Feel.tap()
    }

    /// One ride, from the list.
    func open(ride: UUID) {
        self.ride = ride
        open(.ride)
    }

    func closePage() {
        move { $0.closePage() }
        isMoving = true
    }

    /// The riding page comes.
    func clear() { move { $0.clear() } }

    /// The engine knows where it is at once, but tells it with the next frame, and with none while it is covered.
    private func arrive() {
        move { $0.go(engine.place) }
        isMoving = true
        if here.sceneRests { tilt.stop() }
    }

    /// The wheelie screen comes and goes in one frame, whatever animation this happens in: STOP is never half there.
    private func move(_ change: (inout Whereabouts) -> Void) {
        var next = here
        change(&next)
        guard next != here else { return }
        guard next.hasScene != here.hasScene else {
            here = next
            return
        }
        var atOnce = Transaction()
        atOnce.disablesAnimations = true
        withTransaction(atOnce) { here = next }
    }

    func skipOpening() {
        engine.skipOpening()
        isOpen = true
    }

    func happened(_ event: SceneEvent) {
        switch event {
        case .went: arrive()
        case .apart: isApart = engine.isApart
        case .openingDone: isOpen = true
        case .spoke, .cutMoved, .detent: break
        }
        guard feels else { return }
        switch event {
        case .spoke, .cutMoved: if ticks.heard(at: RideClock.now) { Feel.tick() }
        case .detent: Feel.click()
        case .apart: Feel.lock()
        case .went, .openingDone: break
        }
    }

    // MARK: - Every frame

    func hold(_ jaws: Double?) {
        self.jaws = jaws
        let level = jaws.map { Int($0.rounded()) }
        if level != handLevel { handLevel = level }
    }

    /// `isCovered`: the drawing is about to stop. The display may ask once more after that, and must not wake the sensor.
    func inputs(watts: Double?, level: Int, reduceMotion: Bool, isCovered: Bool) -> SceneInputs {
        let lean = tilt.read(on: limit.tilts && !reduceMotion && !isCovered && !here.sceneRests && isAwake)
        let now = RideClock.now
        if ticks.isDue(at: now) && feels && !isCovered { Feel.tick() }
        if !engine.isStill { lastMoved = now }
        // A trembling hand would otherwise start and stop everything that follows the drawing.
        let moving = now - lastMoved < 0.5
        if moving != isMoving {
            // This can be asked during a layout, when nothing may be published.
            DispatchQueue.main.async { [weak self] in self?.isMoving = moving }
        }
        return SceneInputs(watts: watts, level: level, previewLevel: jaws, tiltX: lean.x, tiltY: lean.y,
                           reduceMotion: reduceMotion, flows: limit.flows)
    }

    func stopTilt() { tilt.stop() }
}

/// The phone's tilt, for depth only. It runs while the drawing asks for it. The wheelie assist has its own motion
/// manager, and this one is stopped before that screen opens.
private struct Tilt {
    private let manager = CMMotionManager()
    private var rest = TiltRest()
    private var lastRead: Double?

    mutating func read(on: Bool) -> (x: Double, y: Double) {
        guard on, manager.isDeviceMotionAvailable else {
            stop()
            return (0, 0)
        }
        if !manager.isDeviceMotionActive {
            manager.deviceMotionUpdateInterval = 1.0 / 30
            manager.startDeviceMotionUpdates()
        }
        let now = RideClock.now
        defer { lastRead = now }
        guard let g = manager.deviceMotion?.gravity else { return (0, 0) }
        return rest.update(g.x, g.y, g.z, dt: now - (lastRead ?? now))
    }

    mutating func stop() {
        guard manager.isDeviceMotionActive || lastRead != nil else { return }
        manager.stopDeviceMotionUpdates()
        rest.forget()
        lastRead = nil
    }
}

/// What the hand feels. One generator each, because a new one is late the first time.
@MainActor
enum Feel {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let answer = UINotificationFeedbackGenerator()

    static func tick() { light.impactOccurred(intensity: 0.5) }
    static func point() { light.impactOccurred() }
    static func tap() { light.impactOccurred(intensity: 0.7) }
    static func click() { rigid.impactOccurred(intensity: 0.6) }
    static func refused() { answer.notificationOccurred(.error) }
    static func lock() { heavy.impactOccurred(intensity: 0.8) }
}
