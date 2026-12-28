import MapKit
import Network
import UIKit

#if targetEnvironment(simulator)
/// For the pictures: when there is a map to take one of, and a phone without a network. Main thread only.
enum MapProof {
    static var isDrawn = false
    static var hasNoNetwork = false
    /// A map that somebody has moved, and a finger on the chart of a ride at this second.
    static var isDragged = false
    static var finger: Double?
}
#endif

/// What every map of the app has in common: Apple's ground in the app's look, a plain one without a signal, and the lines of a
/// path. It never asks MapKit for the phone's position, because that would start a second reader of GPS.
@MainActor
class MapBase: NSObject, MKMapViewDelegate {
    let box = MapBox()
    var map: MKMapView { box.map }
    var clock: () -> Double = { RideClock.now }
    var onPlain: (Bool) -> Void = { _ in }
    /// There is something to take a picture of.
    var isPlaced: Bool { true }

    private var signal = MapSignal()
    private var drawing = PathDrawing()

    private struct Stroke {
        let color: UIColor
        let width: Double
        let cap: CGLineCap
    }
    private var strokes: [ObjectIdentifier: Stroke] = [:]
    /// Each piece is two lines, its black edge and its colour.
    private var sheets: [MKOverlay] = []
    private var tail: [[MKOverlay]] = []
    private var routeLines: [MKOverlay] = []
    private var ground: PlainGround?
    /// Over the names of streets: the bike rides along one all the time, and its name would lie on the path's colours. The
    /// plain ground covers what is left of the names too.
    private static let level = MKOverlayLevel.aboveLabels
    private let network = NWPathMonitor()
    private var toldPlain = false

    init(isSatellite: Bool) {
        super.init()
        map.delegate = self
        map.overrideUserInterfaceStyle = .dark
        map.isPitchEnabled = false
        map.showsCompass = false
        map.showsScale = false
        // Apple's logo and the Legal link stand inside these margins, clear of the edges and of everything on the map.
        map.insetsLayoutMarginsFromSafeArea = false
        map.layoutMargins = Blade.Road.mapMargins
        dress(isSatellite: isSatellite)
    }

    /// The page is gone.
    func stop() {
        network.cancel()
        box.onSize = {}
        map.delegate = nil
    }

    // Here, although only the classes that build on this need them: MapKit finds them only where the class says that it is a delegate.
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? { nil }
    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {}

    // MARK: The ground

    func dress(isSatellite: Bool) {
        if isSatellite {
            map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        } else {
            let plain = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            plain.pointOfInterestFilter = .excludingAll
            plain.showsTraffic = false
            map.preferredConfiguration = plain
        }
    }

    /// Once, when whoever uses this is ready to be told.
    func listen() {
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
        signal.failed(at: clock())
        showGround()
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        #if targetEnvironment(simulator)
        if fullyRendered && isPlaced { MapProof.isDrawn = true }
        #endif
    }

    /// Now and then, because a map that could not load gets another try.
    func lookForSignal() {
        signal.update(now: clock())
        showGround()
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
        guard isPlain != toldPlain else { return }
        toldPlain = isPlain
        // This can be in the middle of SwiftUI's own work.
        DispatchQueue.main.async { [weak self] in self?.onPlain(isPlain) }
    }

    // MARK: Lines

    func drawRoute(_ route: [Spot]) {
        remove(routeLines)
        routeLines = []
        guard route.count > 1 else { return }
        // Two thin rails, so that the path's colour can lie between them.
        let line = polyline(route)
        let inside = polyline(route)
        strokes[ObjectIdentifier(line)] = Stroke(color: Blade.ui(BladeInk.white), width: Blade.Road.rails, cap: .round)
        strokes[ObjectIdentifier(inside)] = Stroke(color: .black, width: Blade.Road.betweenRails, cap: .round)
        routeLines = [line, inside]
        for (i, one) in routeLines.enumerated() { map.insertOverlay(one, at: (ground == nil ? 0 : 1) + i, level: Self.level) }
    }

    func drawPath(_ runs: [ColorRun]) {
        let change = drawing.update(runs)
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

extension Spot {
    init(_ c: CLLocationCoordinate2D) { self.init(lat: c.latitude, lon: c.longitude) }
}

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
