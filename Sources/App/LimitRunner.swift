import Foundation

/// Brings LimitKnock together with the bike: tells it what is heard, gives it the time, and passes its codes to the link.
/// Main thread only. All rules are in LimitKnock, where Linux can test them.
final class LimitRunner {
    // These are set once by AppModel. The simulator's demo has its own.
    var send: (_ code: Int, _ done: @escaping (LimitKnock.Answer) -> Void) -> Void = { _, done in done(.notSent) }
    /// Reads the version again.
    var ask: () -> Void = {}
    var clock: () -> Double = { RideClock.now }
    var bike: () -> LimitKnock.Bike = { LimitKnock.Bike() }
    /// Only when it looks different.
    var onState: (AmpLimit.State) -> Void = { _ in }

    private var knock = LimitKnock()
    private var state = AmpLimit.State()
    private var timer: Timer?

    /// The riding page stays that long.
    var isSending: Bool { knock.isSending(clock()) }

    func heard(version: Int?) {
        knock.heard(version: version, now: clock())
        look()
    }

    func choose(_ step: Int) {
        look()
        _ = knock.choose(step, now: clock())
        look()
    }

    /// Lets the knock see how things are now, and does what it says.
    func look() {
        let now = clock()
        knock.link(bike(), now: now)
        switch knock.tick(now) {
        case let .send(code):
            send(code) { [weak self] answer in
                guard let self else { return }
                self.knock.written(answer, now: self.clock())
                self.look()
            }
        case .ask: ask()
        case nil: break
        }
        keepTime()
        let new = AmpLimit.state(knock.status)
        guard new != state else { return }
        state = new
        onState(new)
    }

    /// As the app reads it after signing in, and only when nothing else is under way. The answer comes as every other record does.
    static func readVersion(_ link: BikeLink, turns: Int = 20) {
        link.queue.async {
            guard link.isReady, !link.wheelieActive else { return }
            if link.isIdle { return link.readHistory(RecordID.versions) { _ in } }
            if turns > 0 { link.queue.asyncAfter(deadline: .now() + 0.05) { readVersion(link, turns: turns - 1) } }
        }
    }

    /// Forty times a second while codes are sent. Otherwise AppModel's own look, once a second, is enough.
    private func keepTime() {
        guard knock.isBusy != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard knock.isBusy else { return }
        let timer = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
