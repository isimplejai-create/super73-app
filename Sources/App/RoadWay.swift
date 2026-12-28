import Foundation

/// Everything about places on the riding page: a picked spot, a search, and the way to a destination. The rules are in Core
/// (`RoadPick`, `PlaceSearch`, `WayThere`). This only asks Apple and tells the page. Only the riding page listens, so none of
/// this makes another screen work. Main thread only.
final class RoadWay: ObservableObject {
    /// What the page shows of the way.
    struct Shown: Equatable {
        var destination: Destination?
        var kind: WayThere.Kind?
        var hasFailed = false
        var showsAdvice = false
        /// While riding, in place of the kind of route.
        var missing: String?
        var info = ""
    }

    @Published private(set) var pick = RoadPick()
    @Published private(set) var search = PlaceSearch()
    @Published private(set) var shown = Shown()
    /// Goes up when there is something new to see as a whole: the bike, the picked place and the route.
    @Published private(set) var looks = 0

    private var way = WayThere()
    private var place: GPSFix?
    private var isStill = false
    private var isMetric = false
    private var clock: () -> Double = { RideClock.now }

    var onGuide: (RoadGuide?) -> Void = { _ in }
    // Replaced by the simulator's demo, which has no network.
    private lazy var apple: AppleMaps = {
        let maps = AppleMaps()
        maps.onNetworkBack = { [weak self] in self?.way.networkIsBack() }
        return maps
    }()
    lazy var askRoute: (WayThere.Ask, @escaping (WayThere.Answer) -> Void) -> Void = { [weak self] in self?.apple.route($0, answer: $1) }
    lazy var askPlaces: (String, Spot, @escaping (PlaceSearch.Answer) -> Void) -> Void = { [weak self] in self?.apple.find($0, near: $1, answer: $2) }

    /// From the app's own look, with every reading and once a second. A second time with the same is almost nothing.
    /// `isAwake`: the app is in front, and not on the wheelie screen. If not, nothing of the way runs. `isSeen`: the riding page is
    /// there. `isStill`: `RoadPageRule` has it.
    func look(clock: @escaping () -> Double, isAwake: Bool, isSeen: Bool, isStill: Bool, position: GPSFix?, isMetric: Bool) {
        (self.clock, self.isStill, self.isMetric) = (clock, isStill, isMetric)
        let now = clock()
        if pick.shown != .nothing {
            pick.follow(isParked: isStill)
            if pick.shown == .nothing { search.clear() }
        }
        if search.words == PlaceSearch.waiting { search.update(now: now) }
        guard isAwake else { return rest() }
        guard shown.destination != nil else {
            place = position
            return
        }
        // Somebody who rides has read it, or will not.
        if !isStill { way.adviceWasRead() }
        ask(way.update(now: now))
        if let position, position != place {
            place = position
            if position.accuracy <= PathFilter.worst && !position.isOld(at: now) { ask(way.heard(position.spot, now: now, mayAsk: isSeen && !isStill)) }
        }
        tell()
    }

    /// The app goes to the back, or the wheelie screen comes. An answer that is on its way finds nobody.
    func rest() { way.rest() }

    // MARK: Picking. All of it only while the bike stands, which `RoadPick` checks once more

    func openSearch() {
        search.clear()
        pick.search(isParked: isStill)
    }

    func find(_ words: String) {
        guard let place, let id = search.ask(words, now: clock()) else { return }
        askPlaces(words, place.spot) { [weak self] in self?.search.answer(id, $0) }
    }

    /// `isInSight`: it was picked on the map, so the map stays where it is.
    func choose(_ spot: Destination, isInSight: Bool = false) {
        pick.pick(spot, isParked: isStill)
        guard pick.spot == spot else { return }
        search.clear()
        if !isInSight { looks += 1 }
    }

    func showRoute() { pick.route(isParked: isStill) }
    func putAway() {
        pick.putAway()
        search.clear()
        way.adviceWasRead()
        tell()
    }

    // MARK: The way

    func go(to there: Destination) {
        guard let place else { return }
        pick.route(isParked: isStill)
        ask(way.go(to: there, from: place.spot, now: clock()))
        tell()
    }

    func clear() {
        pick.putAway()
        way.clear()
        tell()
    }

    func openInAppleMaps(_ place: Destination) { apple.open(place) }

    private func ask(_ next: WayThere.Ask?) {
        guard let next else { return }
        askRoute(next) { [weak self] answer in
            guard let self else { return }
            let hadRoute = self.way.hasRoute
            self.ask(self.way.answer(next.id, answer, now: self.clock()))
            self.tell()
            if !hadRoute && self.way.hasRoute && self.isStill { self.looks += 1 }
        }
    }

    private var told: RoadGuide?

    private func tell() {
        let new = Shown(destination: way.destination, kind: way.kind, hasFailed: way.hasFailed,
                        showsAdvice: way.showsAdvice, missing: way.missing, info: way.destination == nil ? "" : way.info(isMetric: isMetric))
        if new != shown { shown = new }
        let guide = way.guide
        guard guide != told else { return }
        told = guide
        onGuide(guide)
    }
}
