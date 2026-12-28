import Foundation

/// What lies over the riding page while somebody picks a place. Only while the bike stands: as soon as it moves, all of it is gone.
struct RoadPick: Equatable {
    enum Shown: Equatable {
        case nothing, search
        case spot(Destination)
        /// The destination that is set: its kind of route, and the way out of it.
        case route
    }

    private(set) var shown = Shown.nothing

    /// The one on the map that is not a destination yet.
    var spot: Destination? {
        if case let .spot(spot) = shown { return spot }
        return nil
    }

    mutating func search(isParked: Bool) { if isParked { shown = .search } }
    mutating func pick(_ spot: Destination, isParked: Bool) { if isParked { shown = .spot(spot) } }
    mutating func route(isParked: Bool) { if isParked { shown = .route } }
    mutating func putAway() { shown = .nothing }

    /// After every look at the page.
    mutating func follow(isParked: Bool) { if !isParked && shown != .nothing { shown = .nothing } }
}

/// One search at a time, and what the page says about it.
struct PlaceSearch: Equatable {
    enum Answer: Equatable { case found([Destination]), noSignal, noAnswer }

    static let hint = "A place, a shop or an address. The words go to Apple."
    static let waiting = "Searching."

    private(set) var found: [Destination] = []
    /// In place of the list.
    private(set) var words: String? = Self.hint
    /// What was asked for last.
    private(set) var text = ""
    private var id = 0
    private var askedAt: Double?

    /// The number of the question, or nil if there is nothing to search for.
    mutating func ask(_ text: String, now: Double) -> Int? {
        guard text.contains(where: { !$0.isWhitespace }) else { return nil }
        id += 1
        self.text = text
        (found, words, askedAt) = ([], Self.waiting, now)
        return id
    }

    mutating func answer(_ id: Int, _ answer: Answer) {
        guard id == self.id, askedAt != nil else { return }
        askedAt = nil
        switch answer {
        case let .found(list): (found, words) = (list, list.isEmpty ? "Nothing found." : nil)
        case .noSignal: words = "No signal, so no search."
        case .noAnswer: words = "Apple gave no answer. Try again."
        }
    }

    /// Once a second.
    mutating func update(now: Double) {
        if let askedAt, now - askedAt >= WayThere.patience || now < askedAt { answer(id, .noAnswer) }
    }

    mutating func clear() { (found, words, askedAt, text) = ([], Self.hint, nil, "") }
}

/// A finger that stays on the map for half a second picks the spot under it. One that moves the map does not, and neither do two.
struct MapHold {
    static let seconds = 0.5
    /// Points that a finger trembles. Further than that, it moves the map.
    static let slack = 8.0

    private var began: (x: Double, y: Double, t: Double)?
    private var at = (x: 0.0, y: 0.0)

    mutating func down(x: Double, y: Double, now: Double) { (began, at) = ((x, y, now), (x, y)) }

    mutating func moved(x: Double, y: Double) {
        guard let b = began else { return }
        at = (x, y)
        if ((x - b.x) * (x - b.x) + (y - b.y) * (y - b.y)).squareRoot() > Self.slack { began = nil }
    }

    /// A second finger.
    mutating func another() { began = nil }
    mutating func ended() { began = nil }

    /// Where, once.
    mutating func due(at now: Double) -> (x: Double, y: Double)? {
        guard let b = began, now - b.t >= Self.seconds - 1e-6 else { return nil }
        began = nil
        return at
    }
}
