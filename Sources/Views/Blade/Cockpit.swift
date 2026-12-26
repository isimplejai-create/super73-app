import CoreMotion
import SwiftUI
import UIKit

/// What the screens share with the drawing. Values that change with every frame are plain, so they do not make SwiftUI
/// work; only what changes now and then is published. Main thread only.
@MainActor
final class Cockpit: ObservableObject {
    let engine = SceneEngine()

    @Published private(set) var place = Place.bike
    @Published private(set) var isApart = false
    /// The opening is over: words and controls are there.
    @Published private(set) var isOpen = false
    /// Something on the drawing moves, so what is drawn over it has to follow.
    @Published private(set) var isMoving = true
    /// The level in hand while the jaws are held.
    @Published private(set) var handLevel: Int?
    /// A screen that covers everything. Controller, Wheelie and Rides are still build 8's.
    @Published private(set) var cover: Place?

    /// The connection's own buttons are out, although it is connected.
    @Published var showsLink = false

    /// Decorative ticks in the hand. Off while the assist runs.
    var feels = true
    private var jaws: Double?
    private var tilt = Tilt()

    init() {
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

    /// Back from a covering screen.
    func uncover() {
        cover = nil
        if engine.place != .bike { engine.go(.bike) }
        arrive()
    }

    /// The engine knows where it is at once, but tells it with the next frame, and with none while it is covered.
    private func arrive() {
        place = engine.place
        isMoving = true
        let covering: Place? = [.controller, .wheelie, .rides].contains(place) ? place : nil
        if cover != covering { cover = covering }
        if covering != nil { tilt.stop() }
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
        case .spoke, .cutMoved: Feel.tick()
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

    func inputs(watts: Double?, level: Int, reduceMotion: Bool) -> SceneInputs {
        let lean = tilt.read(on: !reduceMotion)
        let moving = !engine.isStill
        if moving != isMoving {
            // This can be asked during a layout, when nothing may be published.
            DispatchQueue.main.async { [weak self] in self?.isMoving = moving }
        }
        return SceneInputs(watts: watts, level: level, previewLevel: jaws, tiltX: lean.x, tiltY: lean.y,
                           reduceMotion: reduceMotion)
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

    static func tick() { light.impactOccurred(intensity: 0.5) }
    static func point() { light.impactOccurred() }
    static func tap() { light.impactOccurred(intensity: 0.7) }
    static func click() { rigid.impactOccurred(intensity: 0.6) }
    static func lock() { heavy.impactOccurred(intensity: 0.8) }
}
