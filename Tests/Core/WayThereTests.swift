import XCTest

/// Directions to a place: what is asked, what the page says meanwhile, and what happens on the way.
final class WayThereTests: XCTestCase {
    private let there = Destination(name: "Made-up Pier", spot: MadeUp.spot(1000, 1000))
    private let from = MadeUp.start

    /// North for 1 km, then east for 1 km.
    private func found(_ kind: WayThere.Kind = .bike) -> WayThere.Found {
        let line = stride(from: 0.0, through: 1000, by: 50).map { MadeUp.spot(0, $0) } + stride(from: 50.0, through: 1000, by: 50).map { MadeUp.spot($0, 1000) }
        return .init(kind: kind, steps: [.init(words: "Start on North Way", at: MadeUp.spot(0)), .init(words: "Turn right onto East Way", at: MadeUp.spot(0, 1000)),
                                         .init(words: "The destination is on your left", at: MadeUp.spot(1000, 1000))], line: line)
    }

    /// On the way, by bike.
    private func going() -> WayThere {
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        XCTAssertNil(way.answer(ask.id, .found(found()), now: 1))
        return way
    }

    // MARK: Asking

    func testABikeRouteIsAskedForFirst() {
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        XCTAssertEqual(ask.kind, .bike)
        XCTAssertEqual(ask.from, from)
        XCTAssertEqual(ask.to, there.spot)
        XCTAssertEqual(way.info(isMetric: false), "Asking Apple for a bike route.")
        XCTAssertNil(way.answer(ask.id, .found(found()), now: 1))
        XCTAssertEqual(way.info(isMetric: false), "Bike route, 1.2 mi")
        XCTAssertEqual(way.info(isMetric: true), "Bike route, 2.0 km")
        XCTAssertEqual(way.guide?.line.count, found().line.count)
    }

    func testWithoutABikeRouteACarRouteAndThePageSaysSo() {
        for answer in [WayThere.Answer.nothing, .noAnswer] {
            var way = WayThere()
            let ask = way.go(to: there, from: from, now: 0)
            let car = way.answer(ask.id, answer, now: 1)
            XCTAssertEqual(car?.kind, .car)
            XCTAssertEqual(way.info(isMetric: false), "No bike route. Asking for a car route.")
            XCTAssertNil(way.answer(car!.id, .found(found(.car)), now: 2))
            XCTAssertEqual(way.info(isMetric: false), "Car route, no highways, 1.2 mi")
        }
    }

    func testFailuresInPlainWords() {
        func end(_ answers: WayThere.Answer...) -> String {
            var way = WayThere(), ask: WayThere.Ask? = way.go(to: there, from: from, now: 0)
            for a in answers { ask = way.answer(ask!.id, a, now: 1) }
            XCTAssertNil(ask)
            XCTAssertNil(way.guide?.turn)
            XCTAssertTrue(way.hasFailed)
            XCTAssertEqual(way.destination, there, "the place stays, for another try and for Apple Maps")
            return way.info(isMetric: false)
        }
        XCTAssertEqual(end(.noSignal), "No signal, so no directions.")
        XCTAssertEqual(end(.nothing, .noSignal), "No signal, so no directions.")
        XCTAssertEqual(end(.nothing, .nothing), "Apple knows no bike route and no car route there.")
        XCTAssertEqual(end(.nothing, .highway), "No bike route, and every car route has a highway.")
        XCTAssertEqual(end(.nothing, .noAnswer), "Apple gave no route. Try again.")
        XCTAssertEqual(end(.noAnswer, .noAnswer), "Apple gave no route. Try again.")
    }

    /// A route with a highway is not for a bike, whatever Apple calls it.
    func testABikeRouteWithAHighwayIsRefused() {
        XCTAssertNil(WayThere.usable([1, 2], hasHighways: { _ in true }))
        XCTAssertEqual(WayThere.usable([1, 2, 3], hasHighways: { $0 == 1 }), 2)
        XCTAssertNil(WayThere.usable([Int](), hasHighways: { _ in false }))
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        XCTAssertEqual(way.answer(ask.id, .highway, now: 1)?.kind, .car)
        // Also on the way, where the old route stays until the new one is there.
        var on = going()
        _ = on.heard(MadeUp.spot(200, 500), now: 20)
        let again = on.heard(MadeUp.spot(210, 500), now: 26)!
        XCTAssertEqual(on.answer(again.id, .highway, now: 27)?.kind, .car)
        XCTAssertTrue(on.hasRoute)
    }

    func testNobodyWaitsForEver() {
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        XCTAssertNil(way.update(now: 9.9))
        let car = way.update(now: 10)
        XCTAssertEqual(car?.kind, .car)
        XCTAssertNil(way.answer(ask.id, .found(found()), now: 11), "an answer that comes too late")
        XCTAssertNotEqual(way.info(isMetric: false), "Bike route, 1.2 mi")
        XCTAssertNil(way.update(now: 19.9))
        XCTAssertNil(way.update(now: 20))
        XCTAssertTrue(way.hasFailed)
        XCTAssertNil(way.update(now: 500))
        XCTAssertEqual(way.info(isMetric: false), "Apple gave no route. Try again.")
        // And again.
        let again = way.go(to: there, from: from, now: 500)
        XCTAssertFalse(way.hasFailed)
        XCTAssertNil(way.answer(again.id, .found(found()), now: 501))
        XCTAssertEqual(way.info(isMetric: false), "Bike route, 1.2 mi")
    }

    func testARouteWithoutALineIsNone() {
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        XCTAssertEqual(way.answer(ask.id, .found(.init(kind: .bike, steps: [], line: [from])), now: 1)?.kind, .car)
    }

    func testClearing() {
        var way = going()
        way.clear()
        XCTAssertNil(way.guide)
        XCTAssertNil(way.destination)
        let ask = way.go(to: there, from: from, now: 0)
        way.clear()
        XCTAssertNil(way.answer(ask.id, .found(found()), now: 1), "the answer comes after it was cleared")
        XCTAssertNil(way.guide)
        XCTAssertNil(way.update(now: 60))
        // Another place was picked before the answer for the first one came.
        let other = way.go(to: Destination(name: "Elsewhere", spot: MadeUp.spot(-900)), from: from, now: 61)
        XCTAssertNil(way.answer(ask.id, .found(found()), now: 62))
        XCTAssertEqual(way.guide?.line, [], "that is the way to somewhere else")
        XCTAssertNotEqual(other.id, ask.id)
    }

    func testAnotherPlaceTakesItsPlace() {
        var way = going()
        let other = Destination(name: nil, spot: MadeUp.spot(-500, 0))
        let ask = way.go(to: other, from: from, now: 5)
        XCTAssertEqual(ask.to, other.spot)
        XCTAssertEqual(way.guide?.line, [], "the old route is gone at once, and the page stays")
        XCTAssertEqual(way.destination?.title, "Spot on the map")
    }

    // MARK: On the way

    func testTheNextTurn() {
        var way = going()
        XCTAssertEqual(way.guide?.turn?.words, "East Way")
        XCTAssertEqual(way.guide?.turn?.way, .right)
        XCTAssertNil(way.heard(MadeUp.spot(0, 700), now: 10))
        XCTAssertEqual(way.guide?.turn?.meters ?? 0, 300, accuracy: 2)
        // The last piece leads to the place itself.
        XCTAssertNil(way.heard(MadeUp.spot(200, 1000), now: 60))
        XCTAssertEqual(way.guide?.turn?.way, .arrive)
        XCTAssertEqual(way.guide?.turn?.words, "Made-up Pier")
        XCTAssertEqual(way.guide?.turn?.meters ?? 0, 800, accuracy: 2)
        XCTAssertEqual(way.info(isMetric: true), "Bike route, 800 m")
        XCTAssertNil(way.heard(MadeUp.spot(985, 1000), now: 160))
        XCTAssertEqual(way.guide?.turn, NextTurn(way: .arrive, words: "You are there", meters: nil))
    }

    func testAfterArrivingItGoesByItself() {
        var way = going()
        _ = way.heard(MadeUp.spot(200, 1000), now: 60)
        _ = way.heard(MadeUp.spot(985, 1000), now: 100)
        XCTAssertNil(way.update(now: 129))
        XCTAssertNotNil(way.guide)
        XCTAssertNil(way.update(now: 130))
        XCTAssertNil(way.guide)
        XCTAssertNil(way.destination)
    }

    func testOffTheRouteItAsksAgainAndKeepsTheOldOne() {
        var way = going()
        XCTAssertNil(way.heard(MadeUp.spot(0, 500), now: 10))
        XCTAssertNil(way.heard(MadeUp.spot(200, 500), now: 20))
        let ask = way.heard(MadeUp.spot(210, 500), now: 26)
        XCTAssertEqual(ask?.kind, .bike)
        XCTAssertEqual(ask?.from, MadeUp.spot(210, 500))
        XCTAssertEqual(way.guide?.turn, NextTurn(way: .off, words: "Off the route", meters: nil))
        XCTAssertFalse(way.guide!.line.isEmpty)
        XCTAssertNil(way.heard(MadeUp.spot(220, 500), now: 27), "one question at a time")
        // No signal: the old route stays, and it is asked for again at most every 20 s.
        XCTAssertNil(way.answer(ask!.id, .noSignal, now: 28))
        XCTAssertFalse(way.hasFailed)
        XCTAssertFalse(way.guide!.line.isEmpty)
        XCTAssertNil(way.heard(MadeUp.spot(230, 500), now: 45))
        let next = way.heard(MadeUp.spot(240, 500), now: 46)
        XCTAssertNotNil(next)
        var new = found()
        new.line = [MadeUp.spot(240, 500), MadeUp.spot(1000, 500), MadeUp.spot(1000, 1000)]
        new.steps = []
        XCTAssertNil(way.answer(next!.id, .found(new), now: 47))
        XCTAssertEqual(way.guide?.line, new.line)
        XCTAssertEqual(way.guide?.turn?.way, .arrive)
    }

    func testNothingIsAskedWhileNobodyLooks() {
        // The phone is locked, or another page is there.
        var way = going()
        XCTAssertNil(way.heard(MadeUp.spot(200, 500), now: 20, mayAsk: false))
        XCTAssertNil(way.heard(MadeUp.spot(210, 500), now: 60, mayAsk: false))
        XCTAssertNotNil(way.heard(MadeUp.spot(220, 500), now: 61), "but at once when somebody does")
    }

    /// The rider stands 60 m from where Apple's line begins, and looks at the phone for two minutes.
    func testStandingAwayFromTheRoadNothingIsAskedAgainAndTheBandIsSteady() {
        var way = WayThere()
        let yard = MadeUp.spot(-60, 0), ask = way.go(to: there, from: yard, now: 0)
        XCTAssertNil(way.answer(ask.id, .found(found()), now: 1))
        let band = NextTurn(way: .off, words: "Ride to the route", meters: nil)
        for t in 2...120 {
            XCTAssertNil(way.heard(MadeUp.spot(-60 - Double(t % 5), Double(t % 3)), now: Double(t)), "\(t) s")
            XCTAssertEqual(way.guide?.turn, band, "\(t) s")
        }
        XCTAssertNil(way.heard(MadeUp.spot(-30, 10), now: 130))
        XCTAssertEqual(way.guide?.turn?.words, "East Way")
        // Now that it has been there, 40 m count.
        _ = way.heard(MadeUp.spot(-80, 100), now: 140)
        XCTAssertNotNil(way.heard(MadeUp.spot(-90, 100), now: 146))
        XCTAssertEqual(way.guide?.turn?.words, "Off the route")
    }

    /// The answer takes a while. How far the bike has come counts from where the question was asked.
    func testRidingAwayBeforeTheRouteWasReachedAsksAgain() {
        var way = WayThere()
        let ask = way.go(to: there, from: MadeUp.spot(-60, 0), now: 0)
        _ = way.heard(MadeUp.spot(-150, 0), now: 5)
        XCTAssertNil(way.answer(ask.id, .found(found()), now: 6))
        XCTAssertNil(way.heard(MadeUp.spot(-240, 0), now: 10))
        XCTAssertEqual(way.heard(MadeUp.spot(-270, 0), now: 15)?.from, MadeUp.spot(-270, 0))
    }

    // MARK: Behind the wheelie screen, a locked phone, and without a network

    func testAQuestionRestsWhileNobodyIsThere() {
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        way.rest()
        XCTAssertNil(way.answer(ask.id, .nothing, now: 2), "or the car question would go out now")
        XCTAssertFalse(way.hasFailed)
        XCTAssertFalse(way.hasRoute)
        // A minute later somebody looks again.
        let again = way.update(now: 60)
        XCTAssertEqual(again?.kind, .bike)
        XCTAssertNil(way.update(now: 61), "once")
        XCTAssertNil(way.answer(again!.id, .found(found()), now: 62))
        XCTAssertTrue(way.hasRoute)
        way.rest()
        XCTAssertNil(way.update(now: 63), "nothing was open")
    }

    func testTheCarQuestionRestsAsWell() {
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        _ = way.answer(ask.id, .nothing, now: 1)
        way.rest()
        XCTAssertEqual(way.update(now: 2)?.kind, .car)
        way.rest()
        way.clear()
        XCTAssertNil(way.update(now: 50), "it was cleared")
    }

    func testAQuestionOnTheWayIsNotKept() {
        var way = going()
        _ = way.heard(MadeUp.spot(200, 500), now: 20)
        let ask = way.heard(MadeUp.spot(210, 500), now: 26)!
        way.rest()
        XCTAssertNil(way.answer(ask.id, .nothing, now: 27))
        XCTAssertNil(way.update(now: 60), "the old route is still there, and being off it asks again")
        XCTAssertNotNil(way.heard(MadeUp.spot(210, 500), now: 60))
    }

    func testWhenTheNetworkComesBackItIsAskedOnceMore() {
        for answer in [WayThere.Answer.noSignal, .noAnswer] {
            var way = WayThere()
            var ask: WayThere.Ask? = way.go(to: there, from: from, now: 0)
            while let one = ask { ask = way.answer(one.id, answer, now: 1) }
            XCTAssertTrue(way.hasFailed)
            XCTAssertNil(way.update(now: 300), "not by itself")
            _ = way.heard(MadeUp.spot(0, 90), now: 300)
            way.networkIsBack()
            let again = way.update(now: 301)
            XCTAssertEqual(again?.kind, .bike)
            XCTAssertEqual(again?.from, MadeUp.spot(0, 90), "from where the bike is now")
            XCTAssertFalse(way.hasFailed)
            _ = way.answer(again!.id, .noSignal, now: 302)
            XCTAssertNil(way.update(now: 330), "once")
            // A network that comes and goes: at most every 20 s, like every other question.
            way.networkIsBack()
            XCTAssertNotNil(way.update(now: 331))
        }
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0)
        _ = way.answer(ask.id, .noSignal, now: 0)
        way.networkIsBack()
        XCTAssertNil(way.update(now: 19))
        XCTAssertNotNil(way.update(now: 20))
    }

    func testTheNetworkAsksNothingThatAppleHasAnswered() {
        for answer in [WayThere.Answer.nothing, .highway] {
            var way = WayThere()
            var ask: WayThere.Ask? = way.go(to: there, from: from, now: 0)
            while let one = ask { ask = way.answer(one.id, answer, now: 1) }
            way.networkIsBack()
            XCTAssertNil(way.update(now: 100))
        }
        var way = going()
        way.networkIsBack()
        XCTAssertNil(way.update(now: 100), "there is a route")
        var none = WayThere()
        none.networkIsBack()
        XCTAssertNil(none.update(now: 100))
    }

    func testThePageSaysThatThereIsNoRoute() {
        var way = WayThere()
        XCTAssertNil(way.missing)
        let ask = way.go(to: there, from: from, now: 0)
        XCTAssertEqual(way.missing, "No route yet")
        _ = way.answer(ask.id, .noSignal, now: 1)
        XCTAssertEqual(way.missing, "No route")
        let again = way.go(to: there, from: from, now: 30)
        _ = way.answer(again.id, .found(found()), now: 31)
        XCTAssertNil(way.missing)
        way.clear()
        XCTAssertNil(way.missing)
    }

    func testAMissingAnswerOnTheWayDoesNotTurnABikeRouteIntoACarRoute() {
        var way = going()
        _ = way.heard(MadeUp.spot(200, 500), now: 20)
        XCTAssertNotNil(way.heard(MadeUp.spot(210, 500), now: 26))
        XCTAssertNil(way.update(now: 36), "it keeps the old one and asks later")
        XCTAssertNil(way.heard(MadeUp.spot(210, 500), now: 37))
        XCTAssertEqual(way.heard(MadeUp.spot(210, 500), now: 46)?.kind, .bike)
        XCTAssertEqual(way.kind, .bike)
    }

    /// Where Apple has no bike routes it answers with a plain error (Cairo, 2026-12-28), which looks like any other. On a car route
    /// that must not keep the old one for ever.
    func testOffACarRouteItAsksForACarRoute() {
        var way = WayThere()
        let ask = way.go(to: there, from: from, now: 0), car = way.answer(ask.id, .noAnswer, now: 1)!
        XCTAssertNil(way.answer(car.id, .found(found(.car)), now: 2))
        _ = way.heard(MadeUp.spot(200, 500), now: 20)
        let again = way.heard(MadeUp.spot(210, 500), now: 26)
        XCTAssertEqual(again?.kind, .car)
        var new = found(.car)
        new.line = [MadeUp.spot(210, 500), MadeUp.spot(1000, 1000)]
        XCTAssertNil(way.answer(again!.id, .found(new), now: 27))
        XCTAssertEqual(way.guide?.line, new.line)
    }

    func testWhereAppleKnowsNoBikeRouteAnyMoreItIsACarRouteAndSaysSo() {
        var way = going()
        _ = way.heard(MadeUp.spot(200, 500), now: 20)
        let ask = way.heard(MadeUp.spot(210, 500), now: 26)!
        let car = way.answer(ask.id, .nothing, now: 27)
        XCTAssertEqual(car?.kind, .car)
        XCTAssertEqual(way.kind, .bike, "until the new one is there")
        XCTAssertNil(way.answer(car!.id, .found(found(.car)), now: 28))
        XCTAssertEqual(way.kind, .car)
    }

    // MARK: The advice

    func testTheAdviceComesOnceForADestination() {
        var way = WayThere()
        XCTAssertFalse(way.showsAdvice)
        let ask = way.go(to: there, from: from, now: 0)
        XCTAssertFalse(way.showsAdvice, "there is no way to check yet")
        _ = way.answer(ask.id, .found(found()), now: 1)
        XCTAssertTrue(way.showsAdvice)
        way.adviceWasRead()
        XCTAssertFalse(way.showsAdvice)
        _ = way.heard(MadeUp.spot(200, 500), now: 20)
        let again = way.heard(MadeUp.spot(210, 500), now: 26)!
        _ = way.answer(again.id, .found(found()), now: 27)
        XCTAssertFalse(way.showsAdvice, "not with a new route to the same place")
        let other = way.go(to: there, from: from, now: 30)
        _ = way.answer(other.id, .found(found()), now: 31)
        XCTAssertTrue(way.showsAdvice)
    }
}
