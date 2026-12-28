import MapKit
import SwiftUI
import UIKit

/// A ride that is over, on Apple's map: its whole path, where it began and ended, where it was fastest, and a dot for a moment.
struct RideMap: UIViewRepresentable {
    let runs: [ColorRun]
    let start, end, top: Spot?
    /// Where the bike was at the moment under the finger. Nil in a gap.
    let dot: Spot?
    let isSatellite: Bool
    let onPlain: (Bool) -> Void

    func makeCoordinator() -> RideDriver { RideDriver(self) }
    func makeUIView(context: Context) -> UIView { context.coordinator.box }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.show(self) }
    static func dismantleUIView(_ view: UIView, coordinator: RideDriver) { coordinator.stop() }
}

@MainActor
final class RideDriver: MapBase {
    private var now: RideMap
    private var isShown = false
    override var isPlaced: Bool { isShown }
    private let dot = MKPointAnnotation()
    private var hasDot = false
    private var signs: [ObjectIdentifier: (words: String, side: SignMark.Side)] = [:]
    private var timer: Timer?

    init(_ first: RideMap) {
        now = first
        super.init(isSatellite: first.isSatellite)
        onPlain = { [weak self] in self?.now.onPlain($0) }
        map.isRotateEnabled = false
        // All of it once the map has a size. After that it stays where a finger puts it.
        box.onSize = { [weak self] in self?.frame() }
        drawPath(first.runs)
        let all: [(Spot?, String, SignMark.Side)] = [(first.start, "Start", .left), (first.end, "End", .right), (first.top, "Top speed", .top)]
        for (spot, words, side) in all {
            guard let spot else { continue }
            let sign = MKPointAnnotation()
            sign.coordinate = CLLocationCoordinate2D(spot)
            signs[ObjectIdentifier(sign)] = (words, side)
            map.addAnnotation(sign)
        }
        listen()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.lookForSignal() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        show(first)
    }

    override func stop() {
        super.stop()
        timer?.invalidate()
    }

    func show(_ new: RideMap) {
        let old = now
        now = new
        if new.isSatellite != old.isSatellite { dress(isSatellite: new.isSatellite) }
        if let spot = new.dot {
            dot.coordinate = CLLocationCoordinate2D(spot)
            if !hasDot { map.addAnnotation(dot) }
        } else if hasDot {
            map.removeAnnotation(dot)
        }
        hasDot = new.dot != nil
    }

    private func frame() {
        guard !isShown else { return }
        let size = box.bounds.size
        let spots = now.runs.flatMap(\.spots) + [now.start, now.end, now.top].compactMap { $0 }
        // Room for the words beside the marks, and for Apple's logo.
        guard let frame = MapFrame(spots, in: .init(width: Double(size.width), height: Double(size.height), top: 44, side: 66, bottom: Blade.Road.legal + 16)) else { return }
        isShown = true
        map.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(frame.center), fromDistance: frame.distance, pitch: 0, heading: 0)
    }

    override func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if annotation === dot { return DotMark(annotation) }
        return signs[ObjectIdentifier(annotation)].map { SignMark(annotation, $0.words, $0.side) }
    }
}

/// Where the bike was at one moment.
private final class DotMark: MKAnnotationView {
    init(_ annotation: MKAnnotation) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        let side = Blade.Road.dot
        bounds = CGRect(x: 0, y: 0, width: side, height: side)
        displayPriority = .required
        zPriority = .max
        collisionMode = .none
        isEnabled = false
        let layer = CAShapeLayer()
        layer.path = CGPath(ellipseIn: bounds.insetBy(dx: 2, dy: 2), transform: nil)
        (layer.fillColor, layer.strokeColor, layer.lineWidth) = (Blade.ui(BladeInk.white).cgColor, UIColor.black.cgColor, 3)
        self.layer.addSublayer(layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }
}

/// A small square on the path, a thin line out of it, and what it is. The words of start and end stand on different sides, because
/// many rides end where they began.
private final class SignMark: MKAnnotationView {
    enum Side { case left, right, top }

    init(_ annotation: MKAnnotation, _ words: String, _ side: Side) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        displayPriority = .required
        collisionMode = .none
        isEnabled = false
        let square = 10.0, line = 12.0
        bounds = CGRect(x: 0, y: 0, width: square, height: square)

        let label = UILabel()
        label.text = words
        label.font = UIFont(name: "SairaExtraCondensed-Medium", size: Blade.Size.caption)
        label.textColor = Blade.ui(BladeInk.white)
        label.textAlignment = .center
        label.backgroundColor = .black
        let size = label.intrinsicContentSize, wide = size.width + 10, high = 20.0
        let away: CGRect, stem: CGRect
        switch side {
        case .left:
            away = CGRect(x: -line - wide, y: (square - high) / 2, width: wide, height: high)
            stem = CGRect(x: -line, y: square / 2 - 0.75, width: line, height: 1.5)
        case .right:
            away = CGRect(x: square + line, y: (square - high) / 2, width: wide, height: high)
            stem = CGRect(x: square, y: square / 2 - 0.75, width: line, height: 1.5)
        case .top:
            away = CGRect(x: (square - wide) / 2, y: -line - high, width: wide, height: high)
            stem = CGRect(x: square / 2 - 0.75, y: -line, width: 1.5, height: line)
        }
        label.frame = away
        label.layer.borderColor = Blade.ui(BladeInk.line).cgColor
        label.layer.borderWidth = 1
        let rod = UIView(frame: stem)
        rod.backgroundColor = Blade.ui(BladeInk.white)
        let block = UIView(frame: bounds)
        block.backgroundColor = .black
        block.layer.borderColor = Blade.ui(BladeInk.white).cgColor
        block.layer.borderWidth = 2.5
        [rod, block, label].forEach(addSubview)
        isAccessibilityElement = true
        accessibilityLabel = words
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }
}
