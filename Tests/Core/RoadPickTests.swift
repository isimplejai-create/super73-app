import XCTest

/// Picking a place: only while standing, and everything for it is gone as soon as the bike moves.
final class RoadPickTests: XCTestCase {
    private let pier = Destination(name: "Made-up Pier", address: "1 North Way", spot: MadeUp.spot(500, 0))

    func testOnlyWhileStanding() {
        var pick = RoadPick()
        pick.search(isParked: false)
        XCTAssertEqual(pick.shown, .nothing)
        pick.pick(pier, isParked: false)
        XCTAssertEqual(pick.shown, .nothing)
        pick.route(isParked: false)
        XCTAssertEqual(pick.shown, .nothing)
        pick.search(isParked: true)
        XCTAssertEqual(pick.shown, .search)
        pick.pick(pier, isParked: true)
        XCTAssertEqual(pick.shown, .spot(pier))
        XCTAssertEqual(pick.spot, pier)
        pick.putAway()
        XCTAssertEqual(pick.shown, .nothing)
        XCTAssertNil(pick.spot)
    }

    func testWhenTheBikeMovesTheRidingPageIsThere() {
        for open in [{ (p: inout RoadPick) in p.search(isParked: true) }, { p in p.pick(Destination(spot: MadeUp.start), isParked: true) },
                     { p in p.route(isParked: true) }] {
            var pick = RoadPick()
            open(&pick)
            pick.follow(isParked: true)
            XCTAssertNotEqual(pick.shown, .nothing)
            pick.follow(isParked: false)
            XCTAssertEqual(pick.shown, .nothing)
            pick.follow(isParked: true)
            XCTAssertEqual(pick.shown, .nothing, "it does not come back by itself")
        }
    }

    /// The page's own rule with real speeds. The app looks at them more often than they come.
    private struct Page {
        var watch = RideWatch(), page = RoadPageRule(), pick = RoadPick(), now = 0.0
        var linked = false

        mutating func hear(_ mph: Double?, after seconds: Double = 1) {
            for i in 1...5 {
                now += seconds / 5
                if i == 5, let mph { watch.gps(mps: mph / 2.236936, at: now) }
                watch.update(now: now, linked: linked, blocked: false)
                page.update(now: now, mph: watch.speed(at: now)?.mph, readAt: watch.readAt(now), isRiding: watch.isRiding, isLeft: watch.isLeft,
                            hasDestination: false, isBlocked: false)
                pick.follow(isParked: page.isStill)
            }
        }
        mutating func search() {
            page.open()
            for _ in 0..<5 { hear(0) }
            pick.search(isParked: page.isStill)
        }
    }

    /// The search closes as soon as the bike rides, however the page was opened.
    func testWithThePagesRule() {
        var road = Page()
        road.search()
        for _ in 0..<60 { road.hear(1) }
        XCTAssertEqual(road.pick.shown, .search)
        road.hear(4)
        road.hear(5)
        XCTAssertEqual(road.pick.shown, .nothing, "also without the bike's Bluetooth")
        XCTAssertTrue(road.page.isOpen)
        // A short stop does not make it a place to stand.
        road.hear(0)
        road.pick.search(isParked: road.page.isStill)
        XCTAssertEqual(road.pick.shown, .nothing)
        for _ in 0..<4 { road.hear(0) }
        road.pick.search(isParked: road.page.isStill)
        XCTAssertEqual(road.pick.shown, .search)
    }

    /// GPS jumps while the bike stands. One reading is looked at several times until the next one comes.
    func testOneSpeedAloneClosesNothing() {
        for linked in [false, true] {
            var road = Page()
            road.linked = linked
            road.search()
            for _ in 0..<10 {
                road.hear(9)
                XCTAssertTrue(road.page.isOpen)
                XCTAssertFalse(road.page.isParked, "everything else on the page is as quick as before")
                XCTAssertEqual(road.watch.isRiding, linked, "and so is the riding page")
                road.hear(0.4)
                road.hear(0)
            }
            road.hear(9)
            for _ in 0..<20 { road.hear(nil) }
            XCTAssertEqual(road.pick.shown, .search)
            road.hear(3.2)
            XCTAssertEqual(road.pick.shown, .search, "the last one before the silence is not the one before this")
        }
    }

    func testTwoSpeedsInARowHaveToBeASecondApart() {
        var road = Page()
        road.search()
        road.hear(4)
        road.hear(4, after: 0.5)
        XCTAssertEqual(road.pick.shown, .search)
        road.hear(4, after: 0.5)
        XCTAssertEqual(road.pick.shown, .nothing)
    }

    // MARK: Search

    func testASearch() {
        var search = PlaceSearch()
        XCTAssertNil(search.ask("   ", now: 0))
        XCTAssertEqual(search.words, PlaceSearch.hint)
        let id = search.ask(" pier ", now: 0)!
        XCTAssertEqual(search.words, "Searching.")
        search.answer(id, .found([pier]))
        XCTAssertEqual(search.found, [pier])
        XCTAssertNil(search.words)
        let next = search.ask("mill", now: 5)!
        XCTAssertEqual(search.found, [], "the old answers are for something else")
        search.answer(id, .found([pier]))
        XCTAssertEqual(search.found, [], "an old answer")
        search.answer(next, .found([]))
        XCTAssertEqual(search.words, "Nothing found.")
        search.answer(search.ask("mill", now: 6)!, .noSignal)
        XCTAssertEqual(search.words, "No signal, so no search.")
        search.answer(search.ask("mill", now: 7)!, .noAnswer)
        XCTAssertEqual(search.words, "Apple gave no answer. Try again.")
    }

    func testASearchDoesNotWaitForEver() {
        var search = PlaceSearch()
        let id = search.ask("pier", now: 100)!
        search.update(now: 109)
        XCTAssertEqual(search.words, "Searching.")
        search.update(now: 110)
        XCTAssertEqual(search.words, "Apple gave no answer. Try again.")
        search.answer(id, .found([pier]))
        XCTAssertEqual(search.found, [], "too late")
        search.clear()
        XCTAssertEqual(search.words, PlaceSearch.hint)
    }

    // MARK: The hold on the map

    func testHalfASecondOnTheMapIsAHold() {
        var hold = MapHold()
        hold.down(x: 100, y: 100, now: 10)
        XCTAssertNil(hold.due(at: 10.49))
        hold.moved(x: 104, y: 97)
        let at = hold.due(at: 10.5)
        XCTAssertEqual(at?.x, 104)
        XCTAssertEqual(at?.y, 97)
        XCTAssertNil(hold.due(at: 11), "once")
    }

    func testADragASecondFingerAndAShortTouchAreNone() {
        var hold = MapHold()
        hold.down(x: 100, y: 100, now: 0)
        hold.moved(x: 109, y: 100)
        hold.moved(x: 100, y: 100)
        XCTAssertNil(hold.due(at: 5), "a drag that comes back is a drag")
        hold.ended()
        hold.down(x: 100, y: 100, now: 10)
        hold.another()
        XCTAssertNil(hold.due(at: 15))
        hold.ended()
        hold.down(x: 100, y: 100, now: 20)
        hold.ended()
        XCTAssertNil(hold.due(at: 25))
        hold.down(x: 100, y: 100, now: 30)
        XCTAssertNil(hold.due(at: 29), "a clock that went back")
    }

    func testTheHoldOnTheMapAndTheHoldOnTheNumbersNeverMix() {
        var t = RoadTouches()
        t.set(.map, isDown: true)
        XCTAssertTrue(t.isMapAlone)
        XCTAssertFalse(t.isHold)
        t.set(.numbers, isDown: true)
        XCTAssertFalse(t.isMapAlone)
        XCTAssertFalse(t.isHold)
        t.set(.map, isDown: false)
        XCTAssertFalse(t.isHold)
        t.set(.numbers, isDown: false)
        t.set(.limit, isDown: true)
        t.set(.map, isDown: true)
        XCTAssertFalse(t.isMapAlone)
    }
}
