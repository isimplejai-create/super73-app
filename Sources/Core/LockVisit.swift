import Foundation

/// How the last code ended, and whether its page is there to show it.
struct LockVisit {
    private(set) var report: LockCode.Report?
    /// The page that is open. Each has its own number, because SwiftUI can say that an old one is gone after a new one came.
    private var page: Int?
    private var wasReady = false

    var isOpen: Bool { page != nil }

    mutating func open(_ page: Int) { self.page = page }

    /// False if it is not this page that is open. What was read is put away, but a code that still goes down tells its end on
    /// the next visit.
    mutating func leave(_ page: Int, isRunning: Bool) -> Bool {
        guard self.page == page else { return false }
        self.page = nil
        if !isRunning { report = nil }
        return true
    }

    mutating func started() { report = nil }
    mutating func ended(_ report: LockCode.Report) { self.report = report }
    mutating func heardLate(_ ok: Bool) { report?.heardLate(ok) }

    /// A bike that was switched off is locked again, so "sent" says nothing any more after another connection. A warning stays:
    /// the app connects again by itself within a second, and the bike may still be at the level where it was left.
    mutating func link(isReady: Bool) {
        guard isReady != wasReady else { return }
        wasReady = isReady
        if report?.stop == nil { report = nil }
        report?.linkIsOver()
    }
}
