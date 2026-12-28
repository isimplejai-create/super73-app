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

    /// With the page's own rule and real speeds: the search closes as soon as the bike rides, however the page was opened.
    func testWithThePagesRule() {
        var watch = RideWatch(), page = RoadPageRule(), pick = RoadPick(), now = 0.0
        func go(_ seconds: Int, mph: Double) {
            for _ in 0..<seconds {
                now += 1
                watch.gps(mps: mph / 2.236936, at: now)
                watch.update(now: now, linked: false, blocked: false)
                page.update(now: now, mph: watch.speed(at: now)?.mph, isRiding: watch.isRiding, isLeft: watch.isLeft, hasDestination: false, isBlocked: false)
                pick.follow(isParked: page.isParked)
            }
        }
        page.open()
        go(5, mph: 0)
        pick.search(isParked: page.isParked)
        go(60, mph: 1)
        XCTAssertEqual(pick.shown, .search)
        go(1, mph: 4)
        XCTAssertEqual(pick.shown, .nothing, "also without the bike's Bluetooth")
        XCTAssertTrue(page.isOpen)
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
