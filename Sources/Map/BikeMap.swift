import MapKit
import Network
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Apple's map with the bike on it: where it is, the way it points, its path and a route. Everything on it comes from the app's
/// own fixes. It never asks MapKit for the phone's position, because that would start a second reader of GPS.
///
/// SwiftUI only hands over new readings here. Whatever moves is moved by the map itself.
struct BikeMap: UIViewRepresentable {
    let fix: GPSFix
    let isOld: Bool
    /// The bike rides, so a map that was dragged away comes back by itself.
    let isMoving: Bool
    let runs: [ColorRun]
    let route: [Spot]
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

    func makeCoordinator() -> MapDriver { MapDriver(self) }
    func makeUIView(context: Context) -> UIView { context.coordinator.box }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.show(self) }
    static func dismantleUIView(_ view: UIView, coordinator: MapDriver) { coordinator.stop() }
}

#if targetEnvironment(simulator)
/// For the pictures: when there is a map to take one of, and a phone without a network. Main thread only.
enum MapProof {
    static var isDrawn = false
    static var hasNoNetwork = false
}
#endif

@MainActor
final class MapDriver: NSObject, MKMapViewDelegate {
    let box = MapBox()
    private var map: MKMapView { box.map }
    private var now: BikeMap

    private var heading = RoadHeading()
    private var follow = MapFollow()
    private var signal = MapSignal()
    private var drawing = PathDrawing()

    private let mark = MKPointAnnotation()
    private var placed: Placed?
    /// What the map was last moved to.
    private struct Placed: Equatable {
        var spot: Spot
        var heading: Double?
        var follows: Bool
    }

    private struct Stroke {
        let color: UIColor
        let width: Double
        let cap: CGLineCap
    }
    private var strokes: [ObjectIdentifier: Stroke] = [:]
    /// Each piece is two lines, its black edge and its colour.
    private var sheets: [MKOverlay] = []
    private var tail: [[MKOverlay]] = []
    private var hasPath = false
    private var routeLines: [MKOverlay] = []
    private var ground: PlainGround?
    /// Over the names of streets: the bike rides along one all the time, and its name would lie on the path's colours. The
    /// plain ground covers what is left of the names too.
    private static let level = MKOverlayLevel.aboveLabels
    private let network = NWPathMonitor()

    init(_ first: BikeMap) {
        now = first
        super.init()
        map.delegate = self
        map.overrideUserInterfaceStyle = .dark
        map.isPitchEnabled = false
        map.showsCompass = false
        map.showsScale = false
        // Apple's logo and the Legal link stand inside these margins, clear of the edges and of everything on the map.
        map.insetsLayoutMarginsFromSafeArea = false
        map.layoutMargins = Blade.Road.mapMargins
        dress()
        map.addGestureRecognizer(MapTouches(onDown: { [weak self] in self?.now.onTouch($0) },
                                            onMove: { [weak self] in self?.dragged() },
                                            onUp: { [weak self] in self?.lifted() }))
        box.onSize = { [weak self] in self?.place(seconds: 0) }
        now.compass.onChange = { [weak self] degrees in
            self?.heading.compass(degrees)
            self?.place(seconds: 0.3)
        }
        heading.compass(now.compass.degrees)
        listen()
        show(first)
    }

    /// The page is gone.
    func stop() {
        network.cancel()
        now.compass.onChange = { _ in }
        box.onSize = {}
        map.delegate = nil
        // SwiftUI is taking the page apart at this moment.
        DispatchQueue.main.async { [now] in now.onTouch(false) }
    }

    // MARK: What the page knows

    func show(_ new: BikeMap) {
        let old = now
        now = new
        let time = new.clock()
        if new.isSatellite != old.isSatellite { dress() }
        if new.route != old.route || (routeLines.isEmpty && !new.route.isEmpty) { drawRoute() }
        // Every reading of the bike comes by here. The same path is seen at once, because it is the same piece of memory.
        if new.runs != old.runs || !hasPath { drawPath() }
        signal.update(now: time)
        showGround()
        if new.centers != old.centers { follow.center() }
        follow.update(now: time, isMoving: new.isMoving)
        tellFollow()
        heading.heard(new.fix, now: time)
        if new.accent != old.accent || new.isOld != old.isOld { dressMark() }
        // GPS speaks once a second, and the map is there when it speaks again.
        place(seconds: new.fix != old.fix ? 1 : 0.3)
    }

    /// What SwiftUI knows.
    private var told = (follows: true, plain: false)

    private func tellFollow() {
        let isOn = follow.isOn
        guard isOn != told.follows else { return }
        told.follows = isOn
        // This can be in the middle of SwiftUI's own work.
        DispatchQueue.main.async { [now] in now.onFollow(isOn) }
    }

    // MARK: Where the map looks

    private func place(seconds: Double) {
        guard box.bounds.width > 0, now.fix.spot.isValid else { return }
        let target = Placed(spot: now.fix.spot, heading: heading.degrees, follows: follow.isOn)
        let isFirst = placed == nil
        guard target != placed || seconds == 0 else { return }
        placed = target
        if isFirst { map.addAnnotation(mark) }

        let camera = map.camera.copy() as! MKMapCamera
        let distance = isFirst ? MapFollow.usual : MapFollow.distance(kept: map.camera.centerCoordinateDistance)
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

    private func dragged() {
        follow.moved(at: now.clock())
        placed?.follows = false
        tellFollow()
    }

    private func lifted() { follow.lifted(at: now.clock()) }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        // Turned by two fingers: the mark still points where the bike points.
        if !follow.isOn { turnMark(map: mapView.camera.heading) }
    }

    // MARK: The mark

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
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

    // MARK: The ground

    private func dress() {
        if now.isSatellite {
            map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        } else {
            let plain = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            plain.pointOfInterestFilter = .excludingAll
            plain.showsTraffic = false
            map.preferredConfiguration = plain
        }
    }

    private func listen() {
        #if targetEnvironment(simulator)
        if MapProof.hasNoNetwork { return signal.network(false) }
        #endif
        network.pathUpdateHandler = { [weak self] path in
            let isThere = path.status == .satisfied
            MainActor.assumeIsolated {
                self?.signal.network(isThere)
                self?.showGround()
            }
        }
        network.start(queue: .main)
    }

    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: Error) {
        signal.failed(at: now.clock())
        showGround()
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        #if targetEnvironment(simulator)
        if fullyRendered && placed != nil { MapProof.isDrawn = true }
        #endif
    }

    /// Under the path and the route, over everything of Apple's.
    private func showGround() {
        let isPlain = signal.isPlain
        if isPlain && ground == nil {
            let tiles = PlainGround(Blade.Road.groundTile())
            ground = tiles
            map.insertOverlay(tiles, at: 0, level: Self.level)
        } else if !isPlain, let tiles = ground {
            map.removeOverlay(tiles)
            ground = nil
        }
        guard isPlain != told.plain else { return }
        told.plain = isPlain
        DispatchQueue.main.async { [now] in now.onPlain(isPlain) }
    }

    // MARK: Lines

    private func drawRoute() {
        remove(routeLines)
        routeLines = []
        guard now.route.count > 1 else { return }
        // Two thin rails, so that the path's colour can lie between them.
        let line = polyline(now.route)
        let inside = polyline(now.route)
        strokes[ObjectIdentifier(line)] = Stroke(color: Blade.ui(BladeInk.white), width: Blade.Road.rails, cap: .round)
        strokes[ObjectIdentifier(inside)] = Stroke(color: .black, width: Blade.Road.betweenRails, cap: .round)
        routeLines = [line, inside]
        for (i, one) in routeLines.enumerated() { map.insertOverlay(one, at: (ground == nil ? 0 : 1) + i, level: Self.level) }
    }

    private func drawPath() {
        hasPath = true
        let change = drawing.update(now.runs)
        if change.isAll {
            remove(sheets + tail.flatMap { $0 })
            (sheets, tail) = ([], [])
        }
        // The new lines first: the other way round, the end of the path would blink with every fix.
        let gone = Array(tail[change.keep...])
        for sheet in change.sheets { sheets += add(sheet) }
        tail = Array(tail[..<change.keep]) + change.pieces.map { add([$0]) }
        remove(gone.flatMap { $0 })
    }

    /// One black edge for all of them, and one line for each colour.
    private func add(_ pieces: [ColorRun]) -> [MKOverlay] {
        let bands = Dictionary(grouping: pieces, by: \.band).sorted { $0.key.rawValue < $1.key.rawValue }
        var lines: [MKOverlay] = [joined(pieces)]
        strokes[ObjectIdentifier(lines[0])] = Stroke(color: .black, width: Blade.Road.edge, cap: .butt)
        for (band, pieces) in bands {
            let line = joined(pieces)
            strokes[ObjectIdentifier(line)] = Stroke(color: Blade.ui(BladeInk.band(band)), width: Blade.Road.path, cap: .round)
            lines.append(line)
        }
        map.addOverlays(lines, level: Self.level)
        return lines
    }

    private func joined(_ pieces: [ColorRun]) -> MKOverlay {
        if pieces.count == 1 { return polyline(pieces[0].spots) }
        return MKMultiPolyline(pieces.map { polyline($0.spots) })
    }

    private func polyline(_ spots: [Spot]) -> MKPolyline {
        MKPolyline(coordinates: spots.map { CLLocationCoordinate2D($0) }, count: spots.count)
    }

    private func remove(_ lines: [MKOverlay]) {
        guard !lines.isEmpty else { return }
        map.removeOverlays(lines)
        for line in lines { strokes[ObjectIdentifier(line)] = nil }
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let ground = overlay as? MKTileOverlay { return MKTileOverlayRenderer(tileOverlay: ground) }
        let renderer: MKOverlayPathRenderer
        switch overlay {
        case let line as MKPolyline: renderer = MKPolylineRenderer(polyline: line)
        case let lines as MKMultiPolyline: renderer = MKMultiPolylineRenderer(multiPolyline: lines)
        default: return MKOverlayRenderer(overlay: overlay)
        }
        if let stroke = strokes[ObjectIdentifier(overlay)] {
            renderer.strokeColor = stroke.color
            renderer.lineWidth = stroke.width
            renderer.lineCap = stroke.cap
            renderer.lineJoin = .round
        }
        return renderer
    }
}

extension CLLocationCoordinate2D {
    init(_ s: Spot) { self.init(latitude: s.lat, longitude: s.lon) }
}

// MARK: - Its parts

/// Holds the map and says when it has a size. Before that, a camera means nothing.
final class MapBox: UIView {
    let map = MKMapView()
    var onSize: () -> Void = {}

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        backgroundColor = .black
        addSubview(map)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard map.frame != bounds else { return }
        map.frame = bounds
        if bounds.width > 0 && bounds.height > 0 { onSize() }
    }
}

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

/// One dark tile everywhere, in place of a map that cannot load. MapKit gives no map for that.
final class PlainGround: MKTileOverlay {
    private let tile: Data

    init(_ tile: Data) {
        self.tile = tile
        super.init(urlTemplate: nil)
        // It covers the map, but MapKit is not told to leave the map out: then Apple's logo would go too, and it belongs on
        // every map.
        canReplaceMapContent = false
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) { result(tile, nil) }
}

/// Watches the fingers on the map and takes nothing away from the map's own gestures.
final class MapTouches: UIGestureRecognizer {
    private let onDown: (Bool) -> Void
    private let onMove, onUp: () -> Void
    private var fingers: Set<UITouch> = []
    private var began = CGPoint.zero
    private var hasMoved = false

    init(onDown: @escaping (Bool) -> Void, onMove: @escaping () -> Void, onUp: @escaping () -> Void) {
        (self.onDown, self.onMove, self.onUp) = (onDown, onMove, onUp)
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
        }
        fingers.formUnion(touches)
        if fingers.count > 1 { move() }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let at = touches.first?.location(in: view) else { return }
        // A finger that only taps trembles by a few points.
        if hasMoved || hypot(at.x - began.x, at.y - began.y) > 8 { move() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }

    private func move() {
        hasMoved = true
        onMove()
    }

    private func lift(_ touches: Set<UITouch>) {
        fingers.subtract(touches)
        if fingers.isEmpty { state = .failed }
    }

    /// Also when the view goes away under a finger.
    override func reset() {
        super.reset()
        fingers = []
        hasMoved = false
        onUp()
        onDown(false)
    }
}
