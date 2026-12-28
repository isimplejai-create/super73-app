import MapKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Apple's map with the bike on it: where it is, the way it points, its path and a route. Everything on it comes from the app's
/// own fixes.
///
/// SwiftUI only hands over new readings here. Whatever moves is moved by the map itself.
struct BikeMap: UIViewRepresentable {
    let fix: GPSFix
    let isOld: Bool
    /// The bike rides, so a map that was dragged away comes back by itself.
    let isMoving: Bool
    let runs: [ColorRun]
    let route: [Spot]
    /// A picked place, or the destination.
    let pin: Spot?
    /// Goes up by one each time there is something new to see as a whole: the bike, the place and the route.
    let looks: Int
    /// Points at the top of the map that words lie on.
    let covered: Double
    let isSatellite: Bool
    /// The colour of the level.
    let accent: SIMD3<Float>
    /// Goes up by one each time somebody wants to see the bike again.
    let centers: Int
    /// The map glides from one fix to the next. Not with Reduce Motion, and not on a hot phone.
    let glides: Bool
    let compass: Compass
    let clock: () -> Double
    let onFollow: (Bool) -> Void
    let onPlain: (Bool) -> Void
    let onTouch: (Bool) -> Void
    /// A finger stayed on the map for half a second.
    let onHold: (Spot) -> Void

    func makeCoordinator() -> MapDriver { MapDriver(self) }
    func makeUIView(context: Context) -> UIView { context.coordinator.box }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.show(self) }
    static func dismantleUIView(_ view: UIView, coordinator: MapDriver) { coordinator.stop() }
}

@MainActor
final class MapDriver: MapBase {
    private var now: BikeMap

    private var heading = RoadHeading()
    private var follow = MapFollow()

    private let mark = MKPointAnnotation()
    private var pin: MKPointAnnotation?
    private var placed: Placed?
    override var isPlaced: Bool { placed != nil }
    /// What the map was last moved to.
    private struct Placed: Equatable {
        var spot: Spot
        var heading: Double?
        var follows: Bool
    }
    private var hasPath = false, hasRoute = false
    /// The camera stands far away, and does not stay there when the bike is followed again.
    private var isFar = false

    init(_ first: BikeMap) {
        now = first
        super.init(isSatellite: first.isSatellite)
        clock = first.clock
        onPlain = { [weak self] in self?.now.onPlain($0) }
        map.addGestureRecognizer(MapTouches(onDown: { [weak self] in self?.now.onTouch($0) },
                                            onMove: { [weak self] in self?.dragged() },
                                            onUp: { [weak self] in self?.lifted() },
                                            onHold: { [weak self] in self?.held(at: $0) }))
        box.onSize = { [weak self] in self?.sized() }
        now.compass.onChange = { [weak self] degrees in
            self?.heading.compass(degrees)
            self?.place(seconds: 0.3)
        }
        heading.compass(now.compass.degrees)
        listen()
        show(first)
        #if targetEnvironment(simulator)
        if MapProof.isDragged { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.dragForPicture() } }
        #endif
    }

    override func stop() {
        super.stop()
        now.compass.onChange = { _ in }
        // SwiftUI is taking the page apart at this moment.
        DispatchQueue.main.async { [now] in now.onTouch(false) }
    }

    // MARK: What the page knows

    func show(_ new: BikeMap) {
        let old = now
        now = new
        let time = new.clock()
        if new.isSatellite != old.isSatellite { dress(isSatellite: new.isSatellite) }
        if new.route != old.route || (!hasRoute && !new.route.isEmpty) {
            hasRoute = !new.route.isEmpty
            drawRoute(new.route)
        }
        // Every reading of the bike comes by here. The same path is seen at once, because it is the same piece of memory.
        if new.runs != old.runs || !hasPath {
            hasPath = true
            drawPath(new.runs)
        }
        lookForSignal()
        if new.pin != pin.map({ Spot($0.coordinate) }) { drawPin() }
        if new.centers != old.centers { follow.center() }
        // Somebody chose a place, or a route to it is there. Also when the page opens again, standing.
        if new.looks != old.looks || (placed == nil && !new.isMoving && (new.pin != nil || !new.route.isEmpty)) { lookAtAll() }
        if new.covered != old.covered && follow.isWide { lookAtAll() }
        follow.update(now: time, isMoving: new.isMoving)
        tellFollow()
        heading.heard(new.fix, now: time)
        if new.accent != old.accent || new.isOld != old.isOld { dressMark() }
        // GPS speaks once a second, and the map is there when it speaks again.
        place(seconds: new.fix != old.fix ? 1 : 0.3)
    }

    /// What SwiftUI knows.
    private var toldFollows = true

    private func tellFollow() {
        let isOn = follow.isOn
        guard isOn != toldFollows else { return }
        toldFollows = isOn
        // This can be in the middle of SwiftUI's own work.
        DispatchQueue.main.async { [now] in now.onFollow(isOn) }
    }

    // MARK: Where the map looks

    private func sized() {
        place(seconds: 0)
        if follow.isWide { lookAtAll() }
    }

    private func place(seconds: Double) {
        guard box.bounds.width > 0, now.fix.spot.isValid else { return }
        let target = Placed(spot: now.fix.spot, heading: heading.degrees, follows: follow.isOn)
        let isFirst = placed == nil
        guard target != placed || seconds == 0 else { return }
        placed = target
        if isFirst { map.addAnnotation(mark) }

        let camera = map.camera.copy() as! MKMapCamera
        let distance = isFirst || isFar ? MapFollow.usual : MapFollow.distance(kept: map.camera.centerCoordinateDistance)
        if target.follows { isFar = false }
        camera.centerCoordinate = CLLocationCoordinate2D(MapFollow.center(target.spot, heading: target.heading, distance: distance))
        camera.centerCoordinateDistance = distance
        camera.pitch = 0
        if let heading = target.heading { camera.heading = heading }

        let change = { [self] in
            mark.coordinate = CLLocationCoordinate2D(target.spot)
            if target.follows { map.camera = camera }
            turnMark(map: target.follows ? camera.heading : map.camera.heading)
        }
        guard !isFirst && now.glides && seconds > 0 else { return UIView.performWithoutAnimation(change) }
        // Without `allowUserInteraction` the map would take no finger for as long as it glides, and that is always.
        UIView.animate(withDuration: seconds, delay: 0, options: [.curveLinear, .beginFromCurrentState, .allowUserInteraction], animations: change)
    }

    /// The bike, the place and the whole route, north at the top.
    private func lookAtAll() {
        follow.look(at: now.clock())
        isFar = true
        let size = box.bounds.size
        guard let frame = MapFrame([now.fix.spot] + [now.pin].compactMap { $0 } + now.route,
                                   in: .init(width: Double(size.width), height: Double(size.height), top: now.covered + 40, side: 40, bottom: Blade.Road.legal + 26)) else { return }
        let camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(frame.center), fromDistance: frame.distance, pitch: 0, heading: 0)
        let change = { [self] in
            map.camera = camera
            turnMark(map: 0)
        }
        guard now.glides && placed != nil else { return UIView.performWithoutAnimation(change) }
        UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction], animations: change)
    }

    private func dragged() {
        follow.moved(at: now.clock())
        placed?.follows = false
        tellFollow()
    }

    private func lifted() { follow.lifted(at: now.clock()) }

    private func held(at point: CGPoint) { now.onHold(Spot(map.convert(point, toCoordinateFrom: map))) }

    override func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        // Turned by two fingers: the mark still points where the bike points.
        if !follow.isOn { turnMark(map: mapView.camera.heading) }
    }

    #if targetEnvironment(simulator)
    /// As if a finger had moved the map.
    private func dragForPicture() {
        dragged()
        let camera = map.camera.copy() as! MKMapCamera
        camera.centerCoordinate = CLLocationCoordinate2D(now.fix.spot.moved(170, toward: (heading.degrees ?? 0) - 60))
        map.camera = camera
    }
    #endif

    private func drawPin() {
        if let pin { map.removeAnnotation(pin) }
        pin = nil
        guard let spot = now.pin else { return }
        let new = MKPointAnnotation()
        new.coordinate = CLLocationCoordinate2D(spot)
        pin = new
        map.addAnnotation(new)
    }

    // MARK: The mark

    override func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if annotation === pin { return PinMark(annotation, accent: now.accent) }
        guard annotation === mark else { return nil }
        let view = BikeMark(annotation: annotation, reuseIdentifier: nil)
        view.dress(accent: now.accent, isOld: now.isOld, points: heading.degrees != nil)
        view.turn((heading.degrees ?? 0) - map.camera.heading)
        return view
    }

    private func dressMark() {
        (map.view(for: mark) as? BikeMark)?.dress(accent: now.accent, isOld: now.isOld, points: heading.degrees != nil)
    }

    private func turnMark(map up: Double) {
        guard let view = map.view(for: mark) as? BikeMark else { return }
        if view.points != (heading.degrees != nil) { dressMark() }
        view.turn((heading.degrees ?? up) - up)
    }
}

// MARK: - Its parts

/// The bike: a blade that points where the bike points. An old place is an empty ring, and so is one without a direction.
final class BikeMark: MKAnnotationView {
    private(set) var points = false
    private let edge = CAShapeLayer(), blade = CAShapeLayer()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        let side = Blade.Road.mark
        bounds = CGRect(x: 0, y: 0, width: side, height: side)
        displayPriority = .required
        zPriority = .max
        collisionMode = .none
        isEnabled = false
        canShowCallout = false
        for layer in [edge, blade] {
            layer.frame = bounds
            layer.lineJoin = .miter
            self.layer.addSublayer(layer)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    func dress(accent: SIMD3<Float>, isOld: Bool, points: Bool) {
        self.points = points
        let shape = isOld || !points ? ring : arrow
        (edge.path, blade.path) = (shape, shape)
        edge.fillColor = UIColor.clear.cgColor
        edge.strokeColor = UIColor.black.cgColor
        edge.lineWidth = 9
        blade.fillColor = isOld ? UIColor.black.withAlphaComponent(0.6).cgColor : Blade.ui(accent).cgColor
        blade.strokeColor = Blade.ui(isOld ? BladeInk.muted : BladeInk.white).cgColor
        blade.lineWidth = 3
        blade.lineDashPattern = isOld ? [5, 3] : nil
        accessibilityLabel = isOld ? "The bike's last position" : "The bike"
    }

    func turn(_ degrees: Double) {
        let turned = CGAffineTransform(rotationAngle: degrees * .pi / 180)
        if transform != turned { transform = turned }
    }

    private var arrow: CGPath {
        let s = bounds.width, path = CGMutablePath()
        path.addLines(between: [CGPoint(x: s * 0.5, y: s * 0.08), CGPoint(x: s * 0.82, y: s * 0.86), CGPoint(x: s * 0.5, y: s * 0.70),
                                CGPoint(x: s * 0.18, y: s * 0.86)])
        path.closeSubpath()
        return path
    }

    private var ring: CGPath { CGPath(ellipseIn: bounds.insetBy(dx: bounds.width * 0.25, dy: bounds.width * 0.25), transform: nil) }
}

/// A picked place: a cross hair, so that what lies under it can be seen.
final class PinMark: MKAnnotationView {
    init(_ annotation: MKAnnotation, accent: SIMD3<Float>) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        let side = Blade.Road.pin
        bounds = CGRect(x: 0, y: 0, width: side, height: side)
        displayPriority = .required
        collisionMode = .none
        isEnabled = false
        let m = side / 2, r = side * 0.27, ring = CGMutablePath()
        ring.addEllipse(in: CGRect(x: m - r, y: m - r, width: 2 * r, height: 2 * r))
        for (x, y) in [(0.0, -1.0), (0, 1), (-1, 0), (1, 0)] {
            ring.move(to: CGPoint(x: m + x * r, y: m + y * r))
            ring.addLine(to: CGPoint(x: m + x * (m - 3), y: m + y * (m - 3)))
        }
        for (color, width) in [(UIColor.black, 7.0), (Blade.ui(BladeInk.white), 3)] {
            let layer = CAShapeLayer()
            (layer.path, layer.fillColor, layer.strokeColor, layer.lineWidth) = (ring, nil, color.cgColor, width)
            self.layer.addSublayer(layer)
        }
        let dot = CAShapeLayer()
        dot.path = CGPath(ellipseIn: CGRect(x: m - 5, y: m - 5, width: 10, height: 10), transform: nil)
        (dot.fillColor, dot.strokeColor, dot.lineWidth) = (Blade.ui(accent).cgColor, UIColor.black.cgColor, 1.5)
        layer.addSublayer(dot)
        accessibilityLabel = "The picked place"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }
}

/// Watches the fingers on the map and takes nothing away from the map's own gestures.
final class MapTouches: UIGestureRecognizer {
    private let onDown: (Bool) -> Void
    private let onMove, onUp: () -> Void
    private let onHold: (CGPoint) -> Void
    private var fingers: Set<UITouch> = []
    private var began = CGPoint.zero
    private var hasMoved = false
    private var hold = MapHold()

    init(onDown: @escaping (Bool) -> Void, onMove: @escaping () -> Void, onUp: @escaping () -> Void, onHold: @escaping (CGPoint) -> Void) {
        (self.onDown, self.onMove, self.onUp, self.onHold) = (onDown, onMove, onUp, onHold)
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if fingers.isEmpty {
            began = touches.first?.location(in: view) ?? .zero
            onDown(true)
            hold.down(x: began.x, y: began.y, now: RideClock.now)
            DispatchQueue.main.asyncAfter(deadline: .now() + MapHold.seconds) { [weak self] in
                // An older touch asks too, and is told no.
                guard let at = self?.hold.due(at: RideClock.now) else { return }
                self?.onHold(CGPoint(x: at.x, y: at.y))
            }
        }
        fingers.formUnion(touches)
        if fingers.count > 1 {
            hold.another()
            move()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let at = touches.first?.location(in: view) else { return }
        hold.moved(x: at.x, y: at.y)
        // A finger that only taps trembles by a few points.
        if hasMoved || hypot(at.x - began.x, at.y - began.y) > MapHold.slack { move() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }

    private func move() {
        hasMoved = true
        onMove()
    }

    private func lift(_ touches: Set<UITouch>) {
        fingers.subtract(touches)
        hold.ended()
        if fingers.isEmpty { state = .failed }
    }

    /// Also when the view goes away under a finger.
    override func reset() {
        super.reset()
        fingers = []
        hasMoved = false
        hold.ended()
        onUp()
        onDown(false)
    }
}
