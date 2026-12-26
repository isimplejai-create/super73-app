import QuartzCore
import SwiftUI
import UIKit

/// The living bike as a view, to fill the whole screen: it tells the engine where the safe areas are by itself.
/// Without a GPU it is black, and everything else goes on: the engine still moves, answers touches and sends events.
struct SceneView: UIViewRepresentable {
    let engine: SceneEngine
    /// Asked once a frame.
    let inputs: () -> SceneInputs
    /// Percent for the number behind the bike, asked once a frame. Nil shows none.
    var battery: () -> Int? = { nil }
    let onEvent: (SceneEvent) -> Void
    var paused = false

    func makeUIView(context: Context) -> SceneSurface {
        SceneSurface(engine)
    }

    func updateUIView(_ view: SceneSurface, context: Context) {
        view.engine = engine
        view.inputs = inputs
        view.battery = battery
        view.onEvent = onEvent
        view.paused = paused
    }
}

/// Steps the engine and draws it, as often as something moves. Everything here is on the main thread. Bluetooth and the
/// wheelie assist have their own queue and never wait for a frame.
final class SceneSurface: UIView {
    var engine: SceneEngine {
        didSet { if engine !== oldValue { setNeedsLayout() } }
    }
    var inputs: () -> SceneInputs = {
        SceneInputs(watts: nil, level: 0, previewLevel: nil, tiltX: 0, tiltY: 0, reduceMotion: false)
    }
    var battery: () -> Int? = { nil }
    var onEvent: (SceneEvent) -> Void = { _ in }
    var paused = false {
        didSet {
            guard paused != oldValue else { return }
            if paused { engine.releaseTouches() }
            setPace()
        }
    }

    private let renderer = Renderer()
    private var link: CADisplayLink?
    private var pace = FramePace.stopped
    /// When the last frame was shown. Nil after a pause, which is not time that the bike should catch up on.
    private var lastFrame: CFTimeInterval?
    private var figure = FigureMotion()
    private var inBackground = UIApplication.shared.applicationState == .background

    override class var layerClass: AnyClass { CAMetalLayer.self }

    init(_ engine: SceneEngine) {
        self.engine = engine
        super.init(frame: .zero)
        backgroundColor = .black
        isOpaque = true
        isMultipleTouchEnabled = true
        if let renderer, let layer = layer as? CAMetalLayer {
            layer.device = renderer.device
            layer.pixelFormat = Renderer.pixelFormat
            layer.framebufferOnly = true
            // The colours are the mockup's, and a browser's are sRGB.
            layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(enteredBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(leavesBackground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    // MARK: - Size

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 && bounds.height > 0 else { return }
        engine.layout = BladeLayout(width: bounds.width, height: bounds.height,
                                    top: safeAreaInsets.top, bottom: safeAreaInsets.bottom)
        if let layer = layer as? CAMetalLayer {
            let scale = max(1, traitCollection.displayScale)
            layer.contentsScale = scale
            layer.drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        }
        // The display link is not going to draw this size.
        if pace == .stopped && window != nil && !inBackground { show(0, inputs()) }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    // MARK: - Time

    /// A display link keeps its target, so it only lives while the view is in a window.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        pace = .stopped
        if window == nil {
            engine.releaseTouches()
        } else {
            let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            link.isPaused = true
            // Also while something scrolls.
            link.add(to: .main, forMode: .common)
            self.link = link
            setNeedsLayout()
        }
        setPace()
    }

    /// iOS ends an app that draws in the background.
    @objc private func enteredBackground() {
        inBackground = true
        engine.releaseTouches()
        setPace()
    }

    @objc private func leavesBackground() {
        inBackground = false
        setPace()
        // A paused view gets its one picture again.
        setNeedsLayout()
    }

    private func setPace() {
        let next = FramePace.choose(visible: window != nil && !inBackground, paused: paused,
                                    still: engine.isStill && figure.isStill)
        guard next != pace, let link else { return }
        pace = next
        if next == .stopped {
            lastFrame = nil
        } else {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: next.lowest, maximum: next.highest,
                                                            preferred: next.preferred)
        }
        link.isPaused = next == .stopped
    }

    @objc private func frame(_ link: CADisplayLink) {
        // When this frame will be seen, not when the work on it began.
        let now = link.targetTimestamp
        let dt = lastFrame.map { now - $0 } ?? 1.0 / 60
        lastFrame = now
        let given = inputs()
        engine.step(dt, given)
        for event in engine.takeEvents() { onEvent(event) }
        show(dt, given)
        setPace()
    }

    private func show(_ dt: Double, _ given: SceneInputs) {
        let percent = battery()
        // The same longest step as the engine's.
        figure.step(min(max(dt, 0), 0.05), visible: engine.showsFigure && percent != nil, tilt: given.tiltX,
                    reduceMotion: given.reduceMotion)
        guard let renderer, let layer = layer as? CAMetalLayer else { return }
        renderer.draw(engine, BatteryFigure(percent: percent, color: given.levelColor, motion: figure), on: layer)
    }

    // MARK: - Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { forward(touches, .began) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { forward(touches, .moved) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { forward(touches, .ended) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { forward(touches, .cancelled) }

    private func forward(_ touches: Set<UITouch>, _ phase: SceneTouch.Phase) {
        guard !paused else { return }
        for touch in touches {
            let at = touch.location(in: self)
            // UIKit keeps one object for a finger from down to up.
            let events = engine.touch(SceneTouch(phase: phase, id: Int(bitPattern: ObjectIdentifier(touch)),
                                                 x: at.x, y: at.y))
            for event in events { onEvent(event) }
        }
        // Do not wait for the next slow frame to become fast.
        setPace()
    }
}
