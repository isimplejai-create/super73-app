import Foundation

/// A place that somebody picked: with the name that Apple gave it, or only as a spot on the map.
struct Destination: Equatable {
    var name: String?
    /// Street and town.
    var address: String?
    var spot: Spot

    var title: String { name ?? "Spot on the map" }
}

/// The way to a destination, from the question to the arrival. It says what is to be asked; whoever talks to Apple brings the
/// answer back. Every question ends after `patience`, whatever happens, so nothing ever waits for ever.
struct WayThere {
    enum Kind: Equatable {
        case bike, car

        var words: String { self == .bike ? "Bike route" : "Car route, no highways" }
    }

    struct Found: Equatable {
        var kind: Kind
        var steps: [RouteWalk.Step]
        var line: [Spot]
    }

    enum Answer: Equatable {
        case found(Found)
        /// Apple knows no such route.
        case nothing
        /// The only car routes have a highway, and those are not for a bike.
        case highway
        case noSignal
        /// An error of another kind, or silence.
        case noAnswer
    }

    struct Ask: Equatable {
        let id: Int
        let kind: Kind
        let from, to: Spot
    }

    static let patience = 10.0
    /// Seconds that "You are there" stays.
    static let farewell = 30.0
    /// A last step so near the end of the route is only its end.
    private static let end = 30.0
    static let advice = "Check the way yourself. Bikes are not allowed on every road."

    private(set) var destination: Destination?
    /// Of the route that is there.
    private(set) var kind: Kind?
    private(set) var showsAdvice = false

    private var failure: Answer?
    private var ask: Ask?
    /// What `update` is to ask, and not before when.
    private var later: (kind: Kind, at: Double)?
    private var askedAt = 0.0
    private var count = 0
    private var walk: RouteWalk?
    private var ways: [TurnWay] = []
    private var state: RouteWalk.State?
    private var last: Spot?
    private var doneAt: Double?
    private var needsAdvice = false

    /// There is no route, and nobody is asking for one.
    var hasFailed: Bool { failure != nil }
    var hasRoute: Bool { walk != nil }

    /// A route with a highway is not for a bike, also when a bike route was asked for. Then the answer is `highway`.
    static func usable<R>(_ routes: [R], hasHighways: (R) -> Bool) -> R? { routes.first { !hasHighways($0) } }

    // MARK: Asking

    mutating func go(to new: Destination, from: Spot, now: Double) -> Ask {
        let count = count
        self = WayThere()
        self.count = count
        (destination, last, needsAdvice) = (new, from, true)
        return question(.bike, now)
    }

    mutating func clear() {
        let count = count
        self = WayThere()
        // An answer that is still on its way finds nobody.
        self.count = count + 1
    }

    private mutating func question(_ kind: Kind, _ now: Double) -> Ask {
        count += 1
        let new = Ask(id: count, kind: kind, from: last ?? destination!.spot, to: destination!.spot)
        (ask, askedAt, failure, later) = (new, now, nil, nil)
        return new
    }

    /// Gives back what is to be asked next.
    mutating func answer(_ id: Int, _ answer: Answer, now: Double) -> Ask? {
        guard let old = ask, old.id == id else { return nil }
        ask = nil
        if case let .found(found) = answer, found.line.count > 1 {
            take(found, from: old.from)
            return nil
        }
        if old.kind == .bike {
            switch answer {
            case .noSignal: break
            // On the way there is a route already. It is not worth less because one answer is missing.
            case .noAnswer where walk != nil: break
            default: return question(.car, now)
            }
        }
        if walk == nil { failure = answer }
        return nil
    }

    private mutating func take(_ found: Found, from: Spot) {
        let new = RouteWalk(steps: found.steps, line: found.line, askedAt: walk?.askedAt, from: from), bends = RouteBends(found.line)
        ways = zip(found.steps, new.stepAlong).map { bends.way(at: $1, said: $0.words) }
        (walk, kind, failure, doneAt) = (new, found.kind, nil, nil)
        if needsAdvice { (showsAdvice, needsAdvice) = (true, false) }
        if let last { state = walk?.update(lat: last.lat, lon: last.lon, now: askedAt) }
    }

    mutating func adviceWasRead() { showsAdvice = false }

    // MARK: On the way

    /// Once a second.
    mutating func update(now: Double) -> Ask? {
        if let doneAt, now - doneAt >= Self.farewell || now < doneAt { clear() }
        if ask == nil, let later, now >= later.at || now < askedAt { return question(later.kind, now) }
        guard let ask, now - askedAt >= Self.patience || now < askedAt else { return nil }
        return answer(ask.id, .noAnswer, now: now)
    }

    /// Behind the wheelie screen or a locked phone nothing is asked. A question that is open is given up, and `update`, which is
    /// not called meanwhile, asks it again afterwards. Its answer would be old, and it can lead to the next question.
    mutating func rest() {
        guard let ask else { return }
        self.ask = nil
        // On the way the old route is still there, and being off it asks again.
        if walk == nil { later = (ask.kind, -.infinity) }
    }

    /// If there is no route because Apple could not be asked, it is asked once more.
    mutating func networkIsBack() {
        guard destination != nil, walk == nil, failure == .noSignal || failure == .noAnswer else { return }
        later = (.bike, askedAt + RouteWalk.askEvery)
    }

    /// With every good fix. `mayAsk`: somebody can see the page, and the bike moves. Standing, a new answer would be the same again.
    mutating func heard(_ spot: Spot, now: Double, mayAsk: Bool = true) -> Ask? {
        last = spot
        guard walk != nil else { return nil }
        state = walk?.update(lat: spot.lat, lon: spot.lon, now: now)
        if state?.isDone == true && doneAt == nil { doneAt = now }
        guard mayAsk, doneAt == nil, ask == nil, walk?.asks(now: now) == true else { return nil }
        // Where there was no bike route a moment ago, there is none now.
        return question(kind ?? .bike, now)
    }

    // MARK: What the page shows

    /// Nil without a destination. While there is no route yet its line is empty.
    var guide: RoadGuide? { destination.map { RoadGuide(line: walk?.line ?? [], turn: turn($0)) } }

    private func turn(_ there: Destination) -> NextTurn? {
        guard let walk, let state else { return nil }
        if doneAt != nil { return NextTurn(way: .arrive, words: "You are there", meters: nil) }
        if state.isOff { return NextTurn(way: .off, words: "Off the route", meters: nil) }
        if !walk.isReached { return NextTurn(way: .off, words: RoadWords.toRoute, meters: nil) }
        if let next = state.next, next < walk.steps.count - 1 || walk.length - walk.stepAlong[next] > Self.end {
            return NextTurn(way: ways[next], words: TurnWords.short(walk.steps[next].words), meters: state.meters)
        }
        return NextTurn(way: .arrive, words: there.title, meters: walk.length - walk.progress)
    }

    /// For somebody who rides: a route was asked for, and there is none. Nil when there is nothing to say.
    var missing: String? { destination == nil || walk != nil ? nil : failure == nil ? "No route yet" : "No route" }

    /// One line for somebody who stands: which kind of route it is and how long, or why there is none.
    func info(isMetric: Bool) -> String {
        if let walk, let kind { return "\(kind.words), \(NextTurn.distance(walk.length - walk.progress, isMetric: isMetric))" }
        if let ask { return ask.kind == .bike ? "Asking Apple for a bike route." : "No bike route. Asking for a car route." }
        switch failure {
        case .noSignal: return "No signal, so no directions."
        case .nothing: return "Apple knows no bike route and no car route there."
        case .highway: return "No bike route, and every car route has a highway."
        default: return "Apple gave no route. Try again."
        }
    }
}
