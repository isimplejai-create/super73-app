import UIKit

/// Brings LockCode together with the bike: tells it what is heard, gives it the time, and passes its levels to the link.
/// Main thread only. All rules are in LockCode, where Linux can test them.
final class LockRunner: ObservableObject {
    /// Why no code can start now. Kept up to date while the page is open.
    @Published private(set) var blocks: [LockCode.Block] = [.notConnected]
    /// Nil when nothing runs.
    @Published private(set) var progress: LockCode.Progress?
    /// How the last one ended, and the page.
    @Published private(set) var visit = LockVisit()
    var report: LockCode.Report? { visit.report }

    typealias Send = (_ level: Int, _ done: @escaping (LockCode.Answer, _ took: Double) -> Void, _ late: @escaping (Bool) -> Void) -> Void
    /// These are set once by AppModel. The simulator's demo has its own.
    var send: Send = { _, done, _ in done(.notSent, 0) }
    var clock: () -> Double = { RideClock.now }
    var bike: () -> LockCode.Bike = { LockCode.Bike() }
    /// Asks the link whether a level still has no answer. The reply comes on the main queue.
    var askLink: (_ reply: @escaping (Bool) -> Void) -> Void = { $0(false) }
    var onRunning: (Bool) -> Void = { _ in }
    var onEnd: (_ report: LockCode.Report, _ isPageOpen: Bool) -> Void = { _, _ in }

    /// In the background nobody looks at the page. A ride keeps the app running there, so its clock has to stop by itself.
    var isInFront = true { didSet { if isInFront != oldValue { keepTime() } } }

    private var code = LockCode()
    private var isLevelOpen = false
    private var pages = 0
    private var wasReady = false
    /// Counts the runs, so that an answer to an old one cannot count for a new one.
    private var turn = 0
    private var timer: Timer?
    private var task: UIBackgroundTaskIdentifier = .invalid

    // MARK: - What is heard

    func heard(level: Int) {
        code.reported(level, now: clock())
        look()
    }
    func heard(mph: Double, from source: LockCode.SpeedSource, at t: Double) {
        code.speed(mph: mph, from: source, at: t)
        look()
    }
    func heard(mA: Int, at t: Double) {
        code.battery(mA: mA, at: t)
        look()
    }

    // MARK: - What the person does

    /// A number for a page that is about to open. It says who it is when it leaves.
    func newPage() -> Int {
        pages += 1
        return pages
    }

    func openPage(_ page: Int) {
        visit.open(page)
        ask()
        look()
        keepTime()
    }

    /// Without the page there is no Cancel, so nothing goes on without it but the way down.
    func leavePage(_ page: Int) {
        guard visit.leave(page, isRunning: code.isRunning) else { return }
        stop(.cancelled)
        look()
        keepTime()
    }

    /// False when it may not start. Then `blocks` says why.
    @discardableResult
    func start(_ goal: LockCode.Goal) -> Bool {
        look()
        guard code.start(goal, now: clock()) else { return false }
        turn += 1
        visit.started()
        // From the first level on, so that the way down is sent even if the app goes to the back at once.
        MainActor.assumeIsolated {
            task = UIApplication.shared.beginBackgroundTask(withName: "lock-code") { [weak self] in self?.endTask() }
        }
        onRunning(true)
        keepTime()
        look()
        return true
    }

    func stop(_ why: LockCode.Stop) {
        code.stop(why)
        look()
    }

    // MARK: - Time

    /// Twenty times a second while a code runs, four times while only the page is open.
    private func keepTime() {
        timer?.invalidate()
        timer = nil
        guard code.isRunning || (visit.isOpen && isInFront) else { return }
        let isRunning = code.isRunning
        let timer = Timer(timeInterval: isRunning ? 0.05 : 0.25, repeats: true) { [weak self] _ in
            if !isRunning { self?.ask() }
            self?.look()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func ask() {
        askLink { [weak self] isOpen in self?.isLevelOpen = isOpen }
    }

    /// Lets the code see how things are now, and does what it says.
    func look() {
        let now = clock()
        var bike = bike()
        bike.isLevelOpen = isLevelOpen
        code.link(bike, now: now)
        // Only a change, because the page listens to every write here.
        if bike.isReady != wasReady {
            wasReady = bike.isReady
            visit.link(isReady: wasReady)
        }
        switch code.tick(now) {
        case let .send(level): write(level)
        case let .over(report): end(report)
        case nil: break
        }
        guard visit.isOpen || code.isRunning || progress != nil else { return }
        // Only what is different, because the page listens.
        let progress = code.progress(now)
        if self.progress != progress { self.progress = progress }
        if !code.isRunning {
            let blocks = code.blocks(now)
            if self.blocks != blocks { self.blocks = blocks }
        }
    }

    private func write(_ level: Int) {
        let mine = turn
        send(level, { [weak self] answer, took in
            guard let self, self.turn == mine else { return }
            self.code.written(answer, now: self.clock(), took: took)
            // Until the link says that it is over.
            if answer == .noAnswer { self.isLevelOpen = true }
            self.look()
        }, { [weak self] ok in
            guard let self, self.turn == mine else { return }
            self.visit.heardLate(ok)
            self.ask()
        })
    }

    private func end(_ report: LockCode.Report) {
        visit.ended(report)
        onRunning(false)
        keepTime()
        onEnd(report, visit.isOpen)
        endTask()
    }

    private func endTask() {
        guard task != .invalid else { return }
        let done = task
        task = .invalid
        MainActor.assumeIsolated { UIApplication.shared.endBackgroundTask(done) }
    }
}
