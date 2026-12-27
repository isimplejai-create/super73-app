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
    var limit = DrawLimit()

    func makeUIView(context: Context) -> SceneSurface {
        SceneSurface(engine)
    }

    func updateUIView(_ view: SceneSurface, context: Context) {
        view.engine = engine
        view.inputs = inputs
        view.battery = battery
        view.onEvent = onEvent
        view.limit = limit
        view.paused = paused
        // SwiftUI comes here for every reading, every change of place and every setting. One of them may move something.
        view.wake()
    }
}

/// Steps the engine and draws it, as often as something moves and the phone allows. Everything here is on the main thread.
/// Bluetooth and the wheelie assist have their own queue and never wait for a frame.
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
    /// What the phone can give now.
    var limit = DrawLimit() {
        didSet { if limit != oldValue { setPace() } }
    }

    private let renderer = Renderer()
    private var link: CADisplayLink?
    private var pacer = FramePacer()
    /// Looks after a drawing in which nothing moves. The display link stands then.
    private var lookout: Timer?
    /// What the display link was told last. Nil when it stands.
    private var rates: FramePace.Rates?
    /// When the last frame was shown. Nil after a pause, which is not time that the bike should catch up on.
    private var lastFrame: CFTimeInterval?
    private var figure = FigureMotion()
    /// A paused view has one try to draw. This remembers that it failed.
    private var missedPicture = false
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
        center.addObserver(self, selector: #selector(becameActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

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
        if pacer.pace == .stopped && window != nil && !inBackground { missedPicture = !show(0, inputs()) }
        wake()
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
        lastFrame = nil
        // The new link starts from standing, whatever the old one did.
        pacer = FramePacer()
        rates = nil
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

    /// In the background Metal refuses new work (`notPermitted`), and work that was handed in but not passed on yet.
    @objc private func enteredBackground() {
        inBackground = true
        engine.releaseTouches()
        setPace()
        renderer?.finishHandingIn()
    }

    @objc private func leavesBackground() {
        inBackground = false
        setPace()
        // A paused view gets its one picture again.
        setNeedsLayout()
    }

    @objc private func becameActive() {
        if missedPicture { setNeedsLayout() }
    }

    /// `dt` is 0 when it is not a frame that asks.
    private func setPace(after dt: Double = 0) {
        _ = pacer.update(visible: window != nil && !inBackground, paused: paused, still: engine.isStill && figure.isStill,
                         flows: engine.lightFlows || figure.hasWaves, dt: dt)
        let pace = pacer.pace
        lookOut(pace == .idle)
        if pace != .stopped { missedPicture = false }
        let new = pace.rates(limit, isTouched: engine.isTouched)
        guard new != rates, let link else { return }
        rates = new
        if let new {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: new.lowest, maximum: new.highest, preferred: new.highest)
        } else {
            lastFrame = nil
        }
        link.isPaused = new == nil
    }

    private func lookOut(_ on: Bool) {
        guard on != (lookout != nil) else { return }
        lookout?.invalidate()
        lookout = nil
        guard on else { return }
        let timer = Timer(timeInterval: FramePace.idleStep, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance(FramePace.idleStep) }
        }
        RunLoop.main.add(timer, forMode: .common)
        lookout = timer
    }

    /// Looks at once instead of within a quarter of a second. Not here and now, because SwiftUI may be in the middle of its
    /// own work. While the display link runs there is nothing to do: its next frame is near.
    func wake() { lookout?.fireDate = Date() }

    @objc private func frame(_ link: CADisplayLink) {
        // When this frame will be seen, not when the work on it began.
        let now = link.targetTimestamp
        let dt = lastFrame.map { now - $0 } ?? 1.0 / 60
        lastFrame = now
        advance(dt)
    }

    private func advance(_ dt: Double) {
        let given = inputs()
        engine.step(dt, given)
        for event in engine.takeEvents() { onEvent(event) }
        show(dt, given)
        setPace(after: dt)
    }

    /// False when there is a GPU and it did not draw.
    @discardableResult
    private func show(_ dt: Double, _ given: SceneInputs) -> Bool {
        let percent = battery()
        // The same longest step as the engine's.
        figure.step(min(max(dt, 0), 0.05), visible: engine.showsFigure && percent != nil, tilt: given.tiltX,
                    reduceMotion: given.reduceMotion, flows: given.flows)
        guard let renderer, let layer = layer as? CAMetalLayer else { return true }
        return renderer.draw(engine, BatteryFigure(percent: percent, color: given.levelColor, motion: figure), on: layer)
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
        // Do not wait for the next slow frame, or the next look, to become fast.
        setPace()
    }
}
