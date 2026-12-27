import Foundation

/// The living bike: everything that moves, worked out from time, touches and readings.
/// A port of the approved mockup (app.js and `Blade` in dirs.js, in reference/blade). It draws nothing:
/// the renderer calls `step` once per frame and then reads the matrices and lines. Main thread only.
/// Nothing in here can send anything to the bike.
final class SceneEngine {
    /// The accent of each level, 0 to 4 (dirs.js, `cols`).
    static let levelColors: [SIMD3<Float>] = [
        SIMD3(139, 149, 157) / 255, SIMD3(89, 185, 140) / 255, SIMD3(74, 165, 226) / 255,
        SIMD3(243, 171, 60) / 255, SIMD3(255, 74, 46) / 255,
    ]

    var layout = BladeLayout(width: 402, height: 874, top: 62, bottom: 34) {
        didSet {
            // SwiftUI sets the same layout again and again, which must not cut a flight short.
            guard layout != oldValue else { return }
            camera.aim(layout.view(place, apart: isApart))
            camera.jump()
            refresh()
        }
    }

    private(set) var place = Place.bike
    private(set) var isApart = false
    /// Seconds since the opening began. Nil when it is finished, or was never started.
    private(set) var openingT: Double?

    // MARK: What the renderer reads

    /// The parts in the order of `Part`, then one that never moves, for lines that belong to no part.
    var partMatrices: [Mat4] { parts.matrices }
    /// Brightness of each part's lines: parts that a place is not about are dimmed.
    var dim: [Float] { parts.dim }
    /// For Metal: z runs from 0 to w. The mockup's WebGL matrix has z from -w to w and is otherwise the same.
    var viewProjection: Mat4 { camera.viewProjection }
    var eye: V3 { camera.eye }
    /// Skin behind `x` and on the near side of `z` is left out, so you see inside.
    var cut: (on: Bool, x: Double, z: Double) { (on: true, x: blade.v, z: 0.0005) }
    /// The opening's scan line: axis (0 is x), position, direction, and how fast its glow falls off.
    /// Nothing beyond the position is drawn; 99 is past everything.
    var scan: SIMD4<Float> { SIMD4(0, Float(openingT == nil ? 99 : scanX), 1, 55) }
    var dynamicLines: [LineInstance] { lines.lines }
    /// Lines from here on ignore depth, the scan and the cut.
    var overStart: Int { lines.overStart }

    // MARK: State

    private var camera = SceneCamera()
    private var parts = SceneParts()
    private var lines: SceneLines
    private var calm = false
    private var pending: [SceneEvent] = []

    /// How far apart the bike is told to be, 0 to 1. It runs to its end by itself, or follows a pinch.
    private var apartness = 0.0
    /// `apartness` when two fingers took hold, and how much wider they are since (0 is the same). Nil when none do.
    private var pinch: (from: Double, by: Double)?
    private var spin = SceneSpin()
    private var fingers = SceneFingers()
    private var tiltX = Spring(0, 60, 13), tiltY = Spring(0, 60, 13)
    /// Seen from the bike's right side, a turn on the screen is a turn the other way on the bike.
    private var wheelDirection = -1.0

    private var scanX = -9.0
    /// The cutting line, metres from the rear axle.
    private var blade = Spring(0.76, 120, 20)
    private var bladeMark = 0.0

    private var rings = SceneRings()
    private var watts: Double?
    private var flow = 0.0
    /// The light on the wire moves. Not on a phone that is too hot.
    private var flows = true

    init(model: BikeModel = .shared) {
        lines = SceneLines(model)
        camera.aim(layout.view(.bike, apart: false))
        camera.jump()
        refresh()
    }

    // MARK: - Going places

    /// The scan line sweeps the bike and leaves the finished drawing behind it.
    func open() {
        if isApart { emit(.apart(false)) }
        if place != .bike { emit(.went(.bike)) }
        place = .bike
        isApart = false
        apartness = 0
        pinch = nil
        fingers.ignore()
        spin.reset()
        parts.assemble()
        // Away from the bike: the scan draws it whole, and lets the cut in when it is nearly done.
        blade.set(-0.6)
        camera.aim(layout.view(.bike, apart: false))
        camera.jump()
        openingT = 0
        scanX = -9
        if calm {
            skipOpening()
            jump()
        }
        refresh()
    }

    /// Shows the finished picture at once, cut included.
    func skipOpening() {
        guard openingT != nil else { return }
        blade.set(Place.bike.cutStop)
        finishOpening()
    }

    private func finishOpening() {
        openingT = nil
        emit(.openingDone)
    }

    /// Going to where you are comes back to the whole bike.
    func go(_ p: Place) {
        skipOpening()
        place = p == place ? .bike : p
        spin.goHome()
        blade.t = place.cutStop
        camera.aim(layout.view(place, apart: isApart))
        if calm { jump() }
        emit(.went(place))
    }

    func setApart(_ on: Bool) {
        guard on != isApart else { return }
        skipOpening()
        isApart = on
        camera.aim(layout.view(place, apart: on))
        if calm { jump() }
        emit(.apart(on))
    }

    /// Reduce Motion: everything is at once where it was going.
    private func jump() {
        camera.jump()
        blade.set(blade.t)
        if pinch == nil { apartness = isApart ? 1 : 0 }
        parts.aim(apart: apartness, place: place)
        parts.jump()
        rings.jump()
        spin.settle(held: fingers.holdsBike)
        refresh()
    }

    // MARK: - Time

    /// `dt` is the only clock. A late frame, or the first after a pause, counts as 0.05 s at most.
    func step(_ dt: Double, _ inputs: SceneInputs) {
        let dt = dt.isFinite ? dt.clamped(0.001, 0.05) : 0.001
        fingers.wait(dt)
        calm = inputs.reduceMotion
        if calm {
            skipOpening()
            // Before `coast`, so that what was let go of does not glide for even one frame.
            spin.settle(held: fingers.holdsBike)
        }

        watts = inputs.watts.flatMap { $0.isFinite ? $0.clamped(0, 10_000) : nil }
        if rings.read(level: inputs.level, preview: inputs.previewLevel) { emit(.detent) }
        for _ in 0..<spin.coast(dt, bikeHeld: fingers.holdsBike, wheelHeld: fingers.holdsWheel) { emit(.spoke) }
        // Tilt is parallax, which is what Reduce Motion is there to stop.
        tiltX.t = calm || !inputs.tiltX.isFinite ? 0 : inputs.tiltX.clamped(-1.4, 1.4)
        tiltY.t = calm || !inputs.tiltY.isFinite ? 0 : inputs.tiltY.clamped(-1.4, 1.4)
        if calm {
            tiltX.set(0)
            tiltY.set(0)
        } else {
            tiltX.step(dt)
            tiltY.step(dt)
        }
        rings.step(dt)
        // A charger's current does not come from the motor, so it does not make the light run backwards.
        flows = inputs.flows
        if flows { flow = (flow + dt * (0.12 + (watts ?? 0) / 2400 * 1.7)).truncatingRemainder(dividingBy: 1) }
        if let t = openingT { sweep(t + dt) }

        camera.step(dt)
        if pinch == nil {
            let pace = dt / Self.apartTime
            apartness += ((isApart ? 1 : 0) - apartness).clamped(-pace, pace)
        }
        parts.aim(apart: apartness, place: place)
        parts.step(dt)
        blade.step(dt)
        if calm { jump() } else { refresh() }
    }

    private func sweep(_ t: Double) {
        openingT = t
        let q = t / 1.25, part = min(1, q)
        scanX = (-0.42).mixed(1.56, part * part * (3 - 2 * part))
        if q >= 0.92 { blade.t = Place.bike.cutStop }
        if q >= 1.05 { finishOpening() }
    }

    // MARK: - The picture

    /// Everything the renderer reads, from where things are now.
    private func refresh() {
        parts.place(wheel: spin.wheel)
        camera.look(width: layout.width, height: layout.height,
                    turn: spin.turn + tiltX.v * 0.16, lean: spin.lean + tiltY.v * 0.12)
        lines.outline(eye: camera.eye, parts: parts.matrices)
        let color = Self.levelColors[rings.shown]
        if let watts = watts, hasLight {
            lines.light(watts: watts, flow: flow, color: color)
        }
        if place == .power {
            lines.rings(rings.angles, around: partPoint(BikeModel.rearAxle, .hub), color: color, alpha: 0.55)
        }
    }

    /// There is light on the wire. At the front wheel it is out of the picture.
    private var hasLight: Bool { watts != nil && openingT == nil && place != .rides }
    /// It moves, also while everything else is still.
    var lightFlows: Bool { hasLight && flows }

    /// Where a point of a part is now that the part may have come off. For labels that point at parts.
    func partPoint(_ p: V3, _ part: Part) -> V3 {
        p + parts.offset(part)
    }

    /// Where a point of the bike is on the screen, and how far it is from the camera. The same point as in the mockup.
    func project(_ p: V3) -> (x: Double, y: Double, w: Double) { camera.project(p) }

    /// Height on the screen of the cutting line, nil where there is none to see or to take hold of.
    var cutLineY: Double? {
        guard openingT == nil, !isApart, place != .rides, place != .wheelie else { return nil }
        return camera.project(V3(blade.v, camera.lookingAtY, 0)).y
    }

    /// Height on the screen of the opening's scan line, nil when there is none.
    var scanLineY: Double? {
        openingT == nil ? nil : camera.project(V3(scanX, camera.lookingAtY, 0)).y
    }

    /// The whole bike seen straight from its side, as its measurement lines need it.
    var isInProfile: Bool {
        place == .bike && !isApart && openingT == nil && apartness == 0 && camera.isStill
            && abs(spin.turn) < 0.05 && abs(spin.lean) < 0.05
    }

    /// At least one finger is on the drawing.
    var isTouched: Bool { !fingers.isEmpty }

    /// Nothing moves except perhaps the light on the wire: the display link may slow down.
    var isStill: Bool {
        openingT == nil && fingers.isEmpty && spin.isStill && apartness == (isApart ? 1 : 0)
            && Self.isSteady(tiltX) && Self.isSteady(tiltY) && blade.isAtRest(3e-4) && camera.isStill
            && parts.isStill(apart: apartness, place: place)
            && (place != .power || rings.isStill)
    }

    // MARK: - Events

    /// What happened since the last call, outside of a touch: in `step`, or because a button called `go`,
    /// `setApart`, `open` or `skipOpening`. Ask after each `step`. Touches return their own events.
    func takeEvents() -> [SceneEvent] {
        guard !pending.isEmpty else { return [] }
        defer { pending.removeAll() }
        return pending
    }

    private func emit(_ event: SceneEvent) {
        // If nobody asks, the wheel must not fill the memory with ticks.
        if event == .spoke && pending.count > 200 { return }
        pending.append(event)
    }

    // MARK: - Touch

    func touch(_ e: SceneTouch) -> [SceneEvent] {
        let earlier = pending
        pending = []
        switch e.phase {
        case .began: began(e)
        case .moved: moved(e)
        case .ended, .cancelled: lifted(e)
        }
        defer { pending = earlier }
        return pending
    }

    /// For a view that pauses or leaves the screen, and may never hear how its touches ended. No tap, no throw,
    /// and a pinch decides nothing.
    func releaseTouches() {
        if fingers.holdsBike { spin.stopBike() }
        if fingers.holdsWheel { spin.stopWheel() }
        pinch = nil
        fingers.forget()
    }

    private func began(_ e: SceneTouch) {
        let start = fingers.began(e)
        if openingT != nil {
            skipOpening()
            fingers.ignore()
            return
        }
        switch start {
        case .ignored: return
        case .pinch:
            // The first finger may have been turning something. Two fingers hold all of it.
            spin.stopBike()
            spin.stopWheel()
            pinch = (from: apartness, by: 0)
        case .first: fingers.hold(grip(at: e))
        }
    }

    /// What is under the first finger: the cutting line, the rear wheel, or else the bike as a whole.
    private func grip(at e: SceneTouch) -> SceneFingers.Grip {
        if let y = cutLineY, abs(e.y - y) < 24, e.x < layout.rulerX {
            bladeMark = (blade.t * 20).rounded(.down)
            return .blade
        }
        let c = project(partPoint(BikeModel.rearAxle, .rear))
        let radius = BikeModel.rearAxle.y * camera.pointsPerMeter * camera.distance / c.w
        let d = hypot(e.x - c.x, e.y - c.y)
        // In Power the wheel is behind the numbers.
        if d < radius * 1.02 && d > radius * 0.22 && place != .power {
            wheelDirection = eye.z > 0 ? -1 : 1
            spin.stopWheel()
            return .wheel(x: c.x, y: c.y, angle: atan2(e.y - c.y, e.x - c.x))
        }
        spin.holdBike()
        return .orbit
    }

    private func moved(_ e: SceneTouch) {
        switch fingers.moved(e) {
        case .none:
            return
        case let .pinch(r):
            guard let from = pinch?.from else { return }
            pinch = (from: from, by: r)
            apartness = (from + r * (r > 0 ? 0.9 : 1.7)).clamped(0, 1)
        case let .blade(dy):
            blade.t = (blade.t - dy / camera.pointsPerMeter).clamped(-0.36, 1.5)
            blade.v = blade.v.mixed(blade.t, 0.6)
            let mark = (blade.t * 20).rounded(.down)
            if mark != bladeMark { emit(.cutMoved) }
            bladeMark = mark
        case let .wheel(d, speed):
            spin.turnWheel(d * wheelDirection, speed: speed.map { $0 * wheelDirection })
        case let .orbit(d, speed):
            // The camera lies on its side, so right on the screen is not right for the camera.
            let c = cos(camera.rollAngle), s = sin(camera.rollAngle), perPoint = 0.0075
            func turned(_ d: SIMD2<Double>) -> SIMD2<Double> {
                SIMD2(-(d.x * c + d.y * s) * perPoint, (d.y * c - d.x * s) * perPoint)
            }
            spin.turnBike(turned(d), speed: speed.map(turned))
        }
    }

    private func lifted(_ e: SceneTouch) {
        let heldBike = fingers.holdsBike, heldWheel = fingers.holdsWheel
        switch fingers.lifted(e) {
        case .none:
            return
        case let .pinch(cancelled):
            guard let (from, by) = pinch else { return }
            pinch = nil
            // Two fingers that only rested on the bike decide nothing.
            guard !cancelled, abs(by) > 0.02 else { return }
            if from == (isApart ? 1 : 0) {
                setApart(isApart ? apartness > 0.72 : apartness > 0.28)
            } else {
                // Caught on its way, it goes the way of the fingers.
                setApart(by > 0)
            }
        case let .released(threw, at):
            if heldBike && !threw { spin.stopBike() }
            if heldWheel && !threw { spin.stopWheel() }
            if let at = at { tap(at.x, at.y) }
        }
    }

    private func tap(_ x: Double, _ y: Double) {
        var nearest: Place?, reach = 64.0
        for p in Place.allCases {
            guard let target = p.target else { continue }
            let q = project(partPoint(target.point, target.part))
            let d = hypot(q.x - x, q.y - y)
            if d < reach { (nearest, reach) = (p, d) }
        }
        // Opening the wheelie screen writes to the bike, and playing with the drawing never may: only its name on the
        // ruler leads there.
        if nearest == .wheelie { return }
        if let p = nearest, p != place {
            go(p)
        } else if place != .bike {
            go(.bike)
        }
    }

    /// Seconds from whole to all the way apart, before the springs of the parts have had their say.
    private static let apartTime = 0.35

    /// A hand always trembles, by up to half a degree (0.023 here). The camera hardly follows that, so it counts as rest.
    private static func isSteady(_ tilt: Spring) -> Bool { abs(tilt.v - tilt.t) < 0.03 && abs(tilt.s) < 0.1 }
}
