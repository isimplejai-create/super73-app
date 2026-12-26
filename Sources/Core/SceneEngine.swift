import Foundation

/// What the scene needs to know from outside, once per frame.
struct SceneInputs {
    /// Watts the battery gives. Nil when there is no reading: then the wire is dark.
    var watts: Double?
    /// The level the bike reports.
    var level: Int
    /// Where the level control's jaws are while a finger holds them.
    var previewLevel: Double?
    /// Tilt of the phone away from how it is usually held, about -1.4 to 1.4; 1 is 22 degrees.
    var tiltX, tiltY: Double
    var reduceMotion: Bool
}

/// A finger on the drawing, in points from the top left.
struct SceneTouch {
    enum Phase { case began, moved, ended, cancelled }
    var phase: Phase
    /// The same number from `began` to `ended`, different for fingers that are down together.
    var id: Int
    var x, y: Double
}

enum SceneEvent: Equatable {
    case went(Place), apart(Bool)
    /// One spoke mark of the turning rear wheel went by, 18 to a turn.
    case spoke
    /// The motor's rings clicked over because the level in hand changed.
    case detent
    /// The cutting line passed one of its 5 cm marks.
    case cutMoved
    case openingDone
}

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

    /// How far apart two fingers hold the bike, 0 to 1.
    private var pinched: Double?

    /// What the finger turned, on top of the camera's own angles, and how fast it still turns.
    private var turn = 0.0, lean = 0.0, turnSpeed = 0.0, leanSpeed = 0.0
    /// The turn eases back to nothing after a trip to another place.
    private var goingHome = false
    private var tiltX = Spring(0, 60, 13), tiltY = Spring(0, 60, 13)
    private var wheel = 0.0, wheelSpeed = 0.0, spokesPassed = 0.0

    private var scanX = -9.0
    /// The cutting line, metres from the rear axle.
    private var blade = Spring(0.76, 120, 20)
    private var bladeMark = 0.0

    private var ringA = Spring(0, 90, 9), ringB = Spring(0, 130, 11), ringC = Spring(0, 70, 8)
    private var watts: Double?
    private var flow = 0.0
    private var level: Int?
    /// The level whose colour is shown: the one in hand, or the bike's.
    private var shown = 0

    private struct Finger {
        var x, y: Double
        let x0, y0: Double
    }
    private enum Gesture {
        case none, ignored, orbit, blade
        case wheel(x: Double, y: Double, angle: Double, direction: Double)
        case pinch(Int, Int, distance: Double, from: Double)
    }
    private var fingers: [Int: Finger] = [:]
    private var gesture = Gesture.none
    private var furthest = 0.0
    /// Seconds since the finger last moved, and how far it has moved in a frame that is not over yet.
    private var quiet = 0.0
    private var unmeasured = SIMD2<Double>(0, 0)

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
        pinched = nil
        gesture = fingers.isEmpty ? .none : .ignored
        (turn, lean, turnSpeed, leanSpeed) = (0, 0, 0, 0)
        goingHome = false
        parts.assemble()
        blade.set(-0.6)
        blade.t = Self.bladeStop(.bike)
        camera.aim(layout.view(.bike, apart: false))
        camera.jump()
        openingT = 0
        scanX = -9
        if calm {
            finishOpening()
            jump()
        }
        refresh()
    }

    func skipOpening() {
        if openingT != nil { finishOpening() }
    }

    private func finishOpening() {
        openingT = nil
        blade.t = Self.bladeStop(.bike)
        emit(.openingDone)
    }

    /// Going to where you are comes back to the whole bike.
    func go(_ p: Place) {
        skipOpening()
        place = p == place ? .bike : p
        turn = Self.halfTurn(turn)
        turnSpeed = 0
        leanSpeed = 0
        goingHome = true
        blade.t = Self.bladeStop(place)
        camera.aim(layout.view(place, apart: isApart))
        if calm { jump() }
        emit(.went(place))
    }

    func setApart(_ on: Bool) {
        guard on != isApart else { return }
        skipOpening()
        isApart = on
        if place == .bike { camera.aim(layout.view(.bike, apart: on)) }
        if calm { jump() }
        emit(.apart(on))
    }

    /// Reduce Motion: everything is at once where it was going.
    private func jump() {
        camera.jump()
        blade.set(blade.t)
        parts.aim(apart: apartness, place: place)
        parts.jump()
        ringA.set(ringA.t)
        ringB.set(ringB.t)
        ringC.set(ringC.t)
        if goingHome { (turn, lean, goingHome) = (0, 0, false) }
        refresh()
    }

    // MARK: - Time

    /// `dt` is the only clock. A late frame, or the first after a pause, counts as 0.05 s at most.
    func step(_ dt: Double, _ inputs: SceneInputs) {
        let dt = dt.isFinite ? dt.clamped(0.001, 0.05) : 0.001
        quiet += dt
        calm = inputs.reduceMotion
        if calm { skipOpening() }

        read(inputs)
        coast(dt)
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
        ringA.step(dt)
        ringB.step(dt)
        ringC.step(dt)
        // A charger's current does not come from the motor, so it does not make the light run backwards.
        flow = (flow + dt * (0.12 + (watts ?? 0) / 2400 * 1.7)).truncatingRemainder(dividingBy: 1)
        if let t = openingT { sweep(t + dt) }

        camera.step(dt)
        parts.aim(apart: apartness, place: place)
        parts.step(dt)
        blade.step(dt)
        if calm { jump() } else { refresh() }
    }

    /// What was let go of keeps moving, and slows down.
    private func coast(_ dt: Double) {
        if case .orbit = gesture {} else {
            turn += turnSpeed * dt
            lean += leanSpeed * dt
            let slower = exp(-dt * 2.6)
            turnSpeed *= slower
            leanSpeed *= slower
            // Seen from right above or below, the bike leans back by itself.
            if goingHome || abs(lean) > 0.9 { lean *= exp(-dt * (goingHome ? 6 : 1.5)) }
            if goingHome { turn *= exp(-dt * 6) }
            if goingHome && abs(turn) < 0.002 && abs(lean) < 0.002 { goingHome = false }
        }
        if case .wheel = gesture {} else {
            wheelSpeed *= exp(-dt * 0.42)
            if abs(wheelSpeed) < 0.05 { wheelSpeed = 0 }
            wheel += wheelSpeed * dt
        }
        let passed = (wheel / (2 * .pi / 18)).rounded(.down)
        for _ in 0..<Int(min(20, abs(passed - spokesPassed))) { emit(.spoke) }
        spokesPassed = passed
    }

    private func read(_ inputs: SceneInputs) {
        watts = inputs.watts.flatMap { $0.isFinite ? $0.clamped(0, 10_000) : nil }
        let now = min(4, max(0, inputs.level))
        // The first level is where the rings are, not a turn.
        if let before = level, before != now {
            ringA.t += 1.9
            ringB.t -= 2.7
            ringC.t += 1.256
        }
        level = now
        guard let hand = inputs.previewLevel, hand.isFinite else {
            shown = now
            return
        }
        let held = Int(hand.clamped(0, 4).rounded())
        if held != shown {
            ringA.t += 0.35
            ringB.t -= 0.5
            emit(.detent)
        }
        shown = held
    }

    private func sweep(_ t: Double) {
        openingT = t
        let q = t / 1.25, part = min(1, q)
        scanX = (-0.42).mixed(1.56, part * part * (3 - 2 * part))
        if q >= 1.05 { finishOpening() }
    }

    // MARK: - The picture

    /// How far apart the bike should be now, 0 to 1.
    private var apartness: Double { pinched ?? (isApart ? 1 : 0) }

    /// Everything the renderer reads, from where things are now.
    private func refresh() {
        parts.place(wheel: wheel)
        camera.look(width: layout.width, height: layout.height,
                    turn: turn + tiltX.v * 0.16, lean: lean + tiltY.v * 0.12)
        lines.outline(eye: camera.eye, parts: parts.matrices)
        let color = Self.levelColors[shown]
        if let watts = watts, openingT == nil, place != .rides {
            lines.light(watts: watts, flow: flow, color: color)
        }
        if place == .power { lines.rings((ringA.v, ringB.v, ringC.v), color: color, alpha: 0.55) }
    }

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

    /// Nothing moves except perhaps the light on the wire: the display link may slow down.
    var isStill: Bool {
        openingT == nil && fingers.isEmpty && wheelSpeed == 0
            && abs(turnSpeed) < 3e-3 && abs(leanSpeed) < 3e-3 && abs(lean) <= 0.9
            && !(goingHome && (abs(turn) > 3e-3 || abs(lean) > 3e-3))
            && tiltX.isAtRest(3e-3) && tiltY.isAtRest(3e-3) && blade.isAtRest(3e-4) && camera.isStill
            && parts.isStill(apart: apartness, place: place)
            && (place != .power || (ringA.isAtRest(3e-3) && ringB.isAtRest(3e-3) && ringC.isAtRest(3e-3)))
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

    private func began(_ e: SceneTouch) {
        fingers[e.id] = Finger(x: e.x, y: e.y, x0: e.x, y0: e.y)
        if openingT != nil {
            skipOpening()
            gesture = .ignored
            return
        }
        if fingers.count == 2, let (other, b) = fingers.first(where: { $0.key != e.id }) {
            gesture = .pinch(e.id, other, distance: max(1, hypot(e.x - b.x, e.y - b.y)), from: isApart ? 1 : 0)
            return
        }
        // A third finger changes nothing.
        guard fingers.count == 1 else { return }
        furthest = 0
        quiet = 0
        unmeasured = SIMD2(0, 0)
        if let y = cutLineY, abs(e.y - y) < 24, e.x < layout.rulerX {
            gesture = .blade
            bladeMark = (blade.t * 20).rounded(.down)
            return
        }
        let c = project(partPoint(BikeModel.rearAxle, .rear))
        let radius = BikeModel.rearAxle.y * camera.pointsPerMeter * camera.distance / c.w
        let d = hypot(e.x - c.x, e.y - c.y)
        // In Power the wheel is behind the numbers.
        if d < radius * 1.02 && d > radius * 0.22 && place != .power {
            // From the left side a turn on the screen is a turn the other way on the bike.
            gesture = .wheel(x: c.x, y: c.y, angle: atan2(e.y - c.y, e.x - c.x), direction: eye.z > 0 ? -1 : 1)
            wheelSpeed = 0
        } else {
            gesture = .orbit
            goingHome = false
            turnSpeed = 0
            leanSpeed = 0
        }
    }

    private func moved(_ e: SceneTouch) {
        guard var finger = fingers[e.id] else { return }
        let dx = e.x - finger.x, dy = e.y - finger.y
        finger.x = e.x
        finger.y = e.y
        fingers[e.id] = finger
        switch gesture {
        case .none, .ignored:
            return
        case let .pinch(a, b, distance, from):
            guard e.id == a || e.id == b, let p = fingers[a], let q = fingers[b] else { return }
            let r = hypot(p.x - q.x, p.y - q.y) / distance - 1
            pinched = (from + r * (r > 0 ? 0.9 : 1.7)).clamped(0, 1)
            return
        case .blade:
            blade.t = (blade.t - dy / camera.pointsPerMeter).clamped(-0.36, 1.5)
            blade.v = blade.v.mixed(blade.t, 0.6)
            let mark = (blade.t * 20).rounded(.down)
            if mark != bladeMark { emit(.cutMoved) }
            bladeMark = mark
        case let .wheel(x, y, before, direction):
            let angle = atan2(e.y - y, e.x - x)
            let d = Self.halfTurn(angle - before) * direction
            gesture = .wheel(x: x, y: y, angle: angle, direction: direction)
            wheel += d
            if let v = speed(SIMD2(d, 0)) { wheelSpeed = wheelSpeed.mixed(v.x.clamped(-70, 70), 0.45) }
        case .orbit:
            // The camera lies on its side, so right on the screen is not right for the camera.
            let c = cos(camera.rollAngle), s = sin(camera.rollAngle), perPoint = 0.0075
            let d = SIMD2(-(dx * c + dy * s) * perPoint, (dy * c - dx * s) * perPoint)
            turn += d.x
            lean += d.y
            if let v = speed(d) {
                turnSpeed = turnSpeed.mixed(v.x, 0.35)
                leanSpeed = leanSpeed.mixed(v.y, 0.35)
            }
        }
        furthest = max(furthest, hypot(e.x - finger.x0, e.y - finger.y0))
    }

    /// Speed of a finger, from the frames since it last moved. Nil for a second move within one frame:
    /// no time has passed, so that one is counted with the next.
    private func speed(_ d: SIMD2<Double>) -> SIMD2<Double>? {
        unmeasured += d
        guard quiet > 0 else { return nil }
        defer {
            quiet = 0
            unmeasured = SIMD2(0, 0)
        }
        return unmeasured / max(0.004, quiet)
    }

    private func lifted(_ e: SceneTouch) {
        guard let finger = fingers.removeValue(forKey: e.id) else { return }
        let cancelled = e.phase == .cancelled
        switch gesture {
        case .none, .ignored:
            break
        case let .pinch(a, b, _, from):
            guard e.id == a || e.id == b else { return }
            let reached = pinched ?? from
            pinched = nil
            gesture = .ignored
            if !cancelled { setApart(from > 0.5 ? reached > 0.72 : reached > 0.28) }
        case .orbit, .wheel, .blade:
            // Another finger's lift does not end this one's drag.
            guard fingers.isEmpty else { return }
            let isTap = !cancelled && max(furthest, hypot(e.x - finger.x0, e.y - finger.y0)) < 9
            // A finger that stopped before it lifted, or that the system took away, throws nothing.
            if cancelled || quiet > Self.stopped {
                if case .orbit = gesture { (turnSpeed, leanSpeed) = (0, 0) }
                if case .wheel = gesture { wheelSpeed = 0 }
            }
            gesture = .none
            if isTap { tap(finger.x, finger.y) }
        }
        if fingers.isEmpty { gesture = .none }
    }

    private func tap(_ x: Double, _ y: Double) {
        var nearest: Place?, reach = 64.0
        for (p, point, part) in Self.targets {
            let q = project(partPoint(point, part))
            let d = hypot(q.x - x, q.y - y)
            if d < reach { (nearest, reach) = (p, d) }
        }
        if let p = nearest, p != place {
            go(p)
        } else if place != .bike {
            go(.bike)
        }
    }

    // MARK: - Blade's own numbers (dirs.js)

    /// Seconds without a move after which a finger counts as standing still.
    private static let stopped = 0.1

    /// Where a tap has to be near to fly somewhere.
    private static let targets: [(Place, V3, Part)] = [
        (.battery, V3(0.67, 0.79, 0), .shell), (.controller, V3(0.57, 0.525, 0), .lid),
        (.power, BikeModel.rearAxle, .hub), (.rides, BikeModel.frontAxle, .front), (.wheelie, V3(0.85, 1.06, 0), .bars),
    ]

    /// Where the cutting line waits in each place. -1 is off the bike.
    private static func bladeStop(_ p: Place) -> Double {
        switch p {
        case .bike: return 0.76
        case .battery: return 1
        case .controller: return 0.66
        case .power: return 0.16
        case .rides, .wheelie: return -1
        }
    }

    /// The same angle between -half and +half a turn.
    private static func halfTurn(_ a: Double) -> Double {
        let r = a.truncatingRemainder(dividingBy: 2 * .pi)
        return r > .pi ? r - 2 * .pi : r < -.pi ? r + 2 * .pi : r
    }
}
