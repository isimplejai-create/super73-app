import XCTest

/// Following a route: the next turn, how far it is, and whether the bike is still on it.
final class RouteWalkTests: XCTestCase {
    private let steps = [("Go east", 0.0, 0.0), ("Turn left", 500, 0), ("Turn right", 500, 300), ("Arrive", 900, 300)]
        .map { RouteWalk.Step(words: $0.0, at: MadeUp.spot($0.1, $0.2)) }
    private let line = [MadeUp.spot(0, 0), MadeUp.spot(250, 0), MadeUp.spot(500, 0), MadeUp.spot(500, 300), MadeUp.spot(900, 300)]

    private func go(_ walk: inout RouteWalk, _ east: Double, _ north: Double = 0, at now: Double = 0) -> RouteWalk.State {
        let spot = MadeUp.spot(east, north)
        return walk.update(lat: spot.lat, lon: spot.lon, now: now)
    }

    func testTheNextTurnAndHowFar() {
        var walk = RouteWalk(steps: steps, line: line)
        XCTAssertEqual(walk.length, 1200, accuracy: 1)
        var state = go(&walk, 0)
        XCTAssertEqual(state.next, 1, "the first step is where it starts")
        XCTAssertEqual(state.meters, 500, accuracy: 1)
        state = go(&walk, 420, 10)
        XCTAssertEqual(state.next, 1)
        XCTAssertEqual(state.meters, 80, accuracy: 1)
        state = go(&walk, 503, 20)
        XCTAssertEqual(state.next, 2)
        XCTAssertEqual(state.meters, 280, accuracy: 1)
        state = go(&walk, 700, 295)
        XCTAssertEqual(state.next, 3)
        XCTAssertEqual(state.meters, 200, accuracy: 1)
        XCTAssertFalse(state.isDone || state.isOff)
        XCTAssertFalse(go(&walk, 874, 300).isDone)
        state = go(&walk, 876, 300)
        XCTAssertTrue(state.isDone)
        XCTAssertEqual(state.meters, 24, accuracy: 1)
    }

    func testNoiseBringsNoTurnBack() {
        var walk = RouteWalk(steps: steps, line: line)
        XCTAssertEqual(go(&walk, 495, 0).next, 1)
        XCTAssertEqual(go(&walk, 500, 6).next, 2)
        XCTAssertEqual(go(&walk, 492, 0).next, 2, "8 m back is GPS")
        XCTAssertEqual(go(&walk, 400, 0).next, 1, "100 m back is the rider")
    }

    func testOffTheRouteAfter5SecondsBeyond40Metres() {
        var walk = RouteWalk(steps: steps, line: line)
        XCTAssertFalse(go(&walk, 200, 39, at: 0).isOff)
        XCTAssertFalse(go(&walk, 200, 45, at: 1).isOff)
        XCTAssertFalse(go(&walk, 200, 60, at: 5.9).isOff)
        XCTAssertTrue(go(&walk, 200, 80, at: 6).isOff)
        XCTAssertFalse(go(&walk, 200, 20, at: 7).isOff)
        XCTAssertFalse(go(&walk, 200, 60, at: 8).isOff, "the count begins anew")
        XCTAssertFalse(go(&walk, 200, 60, at: 2).isOff, "a clock that went back")
        XCTAssertTrue(go(&walk, 200, 60, at: 7).isOff)
    }

    /// A car park or a school yard: the line begins on the road, and the bike is not there yet.
    func testARouteThatWasNeverReachedIsNotLeft() {
        let from = MadeUp.spot(200, 60)
        var walk = RouteWalk(steps: steps, line: line, from: from)
        for t in 0...120 {
            XCTAssertFalse(go(&walk, 200, 60 + Double(t % 7), at: Double(t)).isOff, "\(t) s")
            XCTAssertFalse(walk.isReached)
        }
        // Around the building first: 150 m away from where it was asked for, and the line was 60 m away.
        for t in 121...140 { XCTAssertFalse(go(&walk, 200, 210, at: Double(t)).isOff) }
        XCTAssertFalse(go(&walk, 200, 38, at: 150).isOff)
        XCTAssertTrue(walk.isReached)
        _ = go(&walk, 200, 60, at: 151)
        XCTAssertTrue(go(&walk, 200, 60, at: 156).isOff, "from now on 40 m count")
        XCTAssertTrue(walk.isReached)
    }

    func testRidingAwayFromARouteThatWasNeverReachedIsOff() {
        var walk = RouteWalk(steps: steps, line: line, from: MadeUp.spot(200, 60))
        XCTAssertFalse(go(&walk, 200, 225, at: 0).isOff, "165 m: 60 to the line, and 100 more, are passed")
        XCTAssertFalse(go(&walk, 200, 235, at: 4.9).isOff)
        XCTAssertTrue(go(&walk, 200, 245, at: 5).isOff)
        // A line that begins far away takes longer to get to.
        var far = RouteWalk(steps: steps, line: line, from: MadeUp.spot(200, -400))
        for t in 0...62 { XCTAssertFalse(go(&far, 200, -400 + 6 * Double(t), at: Double(t)).isOff) }
        XCTAssertTrue(far.isReached)
    }

    func testAsksForANewRouteAtMostEvery20Seconds() {
        var walk = RouteWalk(steps: steps, line: line)
        _ = go(&walk, 200, 90, at: 0)
        XCTAssertFalse(walk.asks(now: 0))
        _ = go(&walk, 200, 90, at: 5)
        XCTAssertTrue(walk.asks(now: 5))
        XCTAssertFalse(walk.asks(now: 24))
        // The answer came, and it does not fit either.
        var next = RouteWalk(steps: steps, line: line, askedAt: walk.askedAt)
        _ = go(&next, 200, 90, at: 10)
        _ = go(&next, 200, 90, at: 15)
        XCTAssertFalse(next.asks(now: 15))
        XCTAssertTrue(next.asks(now: 25))
        _ = go(&next, 200, 0, at: 50)
        XCTAssertFalse(next.asks(now: 50), "on the route")
    }

    /// Out and back on one street: both ways are equally near, and the way back is not there yet.
    func testOutAndBackOnTheSameStreet() {
        let out = [MadeUp.spot(0), MadeUp.spot(1000), MadeUp.spot(0)]
        var walk = RouteWalk(steps: [.init(words: "Turn round", at: MadeUp.spot(1000)), .init(words: "Arrive", at: MadeUp.spot(0))], line: out)
        var state = go(&walk, 0)
        XCTAssertFalse(state.isDone, "the end is where it starts")
        XCTAssertEqual(state.next, 0)
        for x in stride(from: 0.0, through: 1000, by: 10) { state = go(&walk, x, 3) }
        XCTAssertFalse(state.isDone)
        for x in stride(from: 990.0, through: 30, by: -10) { state = go(&walk, x, -3) }
        XCTAssertEqual(state.next, 1)
        XCTAssertEqual(state.meters, 30, accuracy: 2)
        XCTAssertFalse(state.isDone)
        XCTAssertTrue(go(&walk, 10).isDone)
    }

    func testARouteThatIsNoLine() {
        for line in [[], [MadeUp.spot(0)]] {
            var walk = RouteWalk(steps: [], line: line)
            XCTAssertEqual(go(&walk, 5), RouteWalk.State(next: nil, meters: 0, isOff: false, isDone: false))
        }
        // The same place twice is a line of no length.
        var walk = RouteWalk(steps: steps, line: [MadeUp.spot(0), MadeUp.spot(0), MadeUp.spot(100)])
        XCTAssertEqual(go(&walk, 50).meters, 50, accuracy: 1)
        XCTAssertFalse(walk.update(lat: .nan, lon: 0, now: 1).isDone)
    }

    func testALongRouteIsQuick() {
        let long = (0..<20_000).map { MadeUp.spot(5 * Double($0), 20 * sin(Double($0) / 40)) }
        var walk = RouteWalk(steps: (1..<300).map { .init(words: "\($0)", at: long[$0 * 60]) }, line: long)
        // 100 km. A debug build on CI's old Mac takes 45 ms for each place, and one comes every second.
        let began = Date()
        for i in 0..<20 { XCTAssertFalse(go(&walk, 8 * Double(i), at: Double(i)).isOff) }
        XCTAssertLessThan(Date().timeIntervalSince(began), 3)
    }
}
