import XCTest

/// What the band over the map says: Apple's sentence made short where that is certain, and the way the route itself bends.
final class TurnWordsTests: XCTestCase {
    func testTheNameOfTheRoadIsEnough() {
        for (said, short) in [
            ("Turn right onto Acres Road", "Acres Road"),
            ("Turn left onto W 4th St", "W 4th St"),
            ("Turn slightly left onto Market St", "Market St"),
            ("Slight right onto Harbor Blvd", "Harbor Blvd"),
            ("Make a sharp left onto The Embarcadero", "The Embarcadero"),
            ("Bear right onto Fell St", "Fell St"),
            ("Keep left at the fork onto Pier Rd", "Pier Rd"),
            ("At the end of the road, turn right onto Mill Lane", "Mill Lane"),
            ("At the traffic light, turn left onto Oak St", "Oak St"),
            ("Continue onto Upper Cross Road", "Upper Cross Road"),
            ("Continue on Chesterfield Avenue", "Chesterfield Avenue"),
            ("Continue straight to stay on Bay Trail", "Bay Trail"),
            ("Continue straight onto Bay Trail", "Bay Trail"),
            ("Turn right onto Bay St toward Pier 39", "Bay St"),
            ("Turn right onto Stratford on Avon Way", "Stratford on Avon Way"),
            ("Turn left onto Right Bank Road", "Right Bank Road"),
            // As Apple answered on 2026-12-28 in the simulator of iOS 18.
            ("Take a slight right turn onto John F Kennedy Dr", "John F Kennedy Dr"),
            ("Take a sharp right turn onto Bowling Green Dr", "Bowling Green Dr"),
            ("Take a left onto John F Kennedy Dr", "John F Kennedy Dr"),
            ("Continue straight onto the path", "the path"),
            ("Keep left onto the path", "the path"),
            ("At the roundabout, turn left onto Acres Road", "Acres Road"),
            ("At the roundabout, take the second exit onto Chesterfield Avenue", "2nd exit, Chesterfield Avenue"),
            ("At the roundabout, take the 3rd exit onto Acres Road", "3rd exit, Acres Road"),
            ("At the traffic circle, take the first exit onto Main St", "1st exit, Main St"),
        ] { XCTAssertEqual(TurnWords.short(said), short, said) }
    }

    /// Whatever is not certain stays as Apple said it. Cut at its end it can be too short, but never the wrong road.
    func testWhatIsNotCertainStaysWhole() {
        for said in [
            "Turn left", "Make a U-turn", "Take exit 5A toward Marina", "Take the ramp onto I-280 N", "Take the stairs onto Pier St",
            "Turn right onto A St, then turn left onto B St", "Turn right onto A St and immediately turn left",
            "Turn right onto A St and keep left", "Walk your bike onto the path", "Use the crosswalk onto Bay St", "Turn right onto ",
            "Turn left at Bay St onto the path", "The destination is on your right", "Arrive at Pier 39", "Take the ferry onto Island Rd",
            "Rechts abbiegen auf Hauptstraße", "Tournez à droite sur Rue de la Paix", "右折してください", "", "onto", " onto Bay St",
            "Dismount and turn right", "Dismount and turn right onto Bay St", "Prepare to park your car near Bay St", "Continue ahead", "Proceed to the route",
            "Take a sharp right turn", "Do not turn right onto Bay St", "At the roundabout, take the exit onto Bay St",
        ] { XCTAssertEqual(TurnWords.short(said), said, said) }
    }

    func testTheSideThatAppleSays() {
        for (said, side) in [
            ("Turn right onto Left Bank Road", TurnWords.Side.right), ("Turn left", .left), ("Keep left at the fork", .left),
            ("Slight right onto Harbor Blvd", .right), ("At the end of the road, turn right onto Mill Lane", .right),
            ("Take a slight left turn", .left), ("Take a right", .right), ("At the roundabout, turn left onto Acres Road", .left),
            ("Make a U-turn", .back), ("At the traffic light, make a U-turn onto Oak St", .back),
        ] { XCTAssertEqual(TurnWords.side(said), side, said) }
        for said in ["Continue onto Right Bank Road", "The destination is on your right", "At the roundabout, take the first exit onto Left St",
                     "Rechts abbiegen", "", "Turn right onto A St, then turn left onto B St", "Take the left ramp"] {
            XCTAssertNil(TurnWords.side(said), said)
        }
    }

    // MARK: The bend

    private func line(_ xy: [(Double, Double)]) -> [Spot] { xy.map { MadeUp.spot($0.0, $0.1) } }

    func testTheBendOfTheRoute() {
        // North for 200 m, then so many degrees to the right.
        for degrees in [0.0, 45, 90, 135, -45, -90, -135, 179, -30] {
            let a = degrees * .pi / 180
            let route = line([(0, 0), (0, 100), (0, 200), (100 * sin(a), 200 + 100 * cos(a))])
            XCTAssertEqual(RouteBends(route).degrees(at: 200), degrees, accuracy: 1, "\(degrees)")
        }
    }

    func testARoundCornerIsTheWholeCorner() {
        // A curve with a radius of 8 m, in pieces of 15 degrees, from north to east.
        var xy = [(0.0, 0.0), (0, 192)]
        for i in 1...6 { let a = Double(i) * 15 * .pi / 180; xy.append((8 - 8 * cos(a), 192 + 8 * sin(a))) }
        xy.append((150, 200))
        XCTAssertEqual(RouteBends(line(xy)).degrees(at: 192), 90, accuracy: 15)
        XCTAssertEqual(TurnWay(degrees: RouteBends(line(xy)).degrees(at: 192)), .right)
    }

    func testABendAtAnEndIsNone() {
        let route = line([(0, 0), (0, 100), (100, 100)])
        XCTAssertEqual(RouteBends(route).degrees(at: 0), 0, accuracy: 0.1)
        XCTAssertEqual(RouteBends(route).degrees(at: 200), 0, accuracy: 0.1)
        XCTAssertEqual(RouteBends([]).degrees(at: 0), 0)
        XCTAssertEqual(RouteBends([MadeUp.start]).degrees(at: 0), 0)
        XCTAssertEqual(RouteBends([MadeUp.start, MadeUp.start]).degrees(at: 0), 0)
    }

    func testAroundARoundaboutItIsWhereTheRoadGoesOn() {
        // From the south, clockwise around a circle of 15 m, and out to the west, to the north and to the east.
        for (out, way) in [(270.0, TurnWay.left), (0, .straight), (90, .right)] {
            var xy = [(0.0, -200.0), (0, -15)]
            // Clockwise from the south: west comes first.
            let end = out == 270 ? 90.0 : out == 0 ? 180 : 270
            for a in stride(from: 15.0, through: end, by: 15) { xy.append((-15 * sin(a * .pi / 180), -15 * cos(a * .pi / 180))) }
            let o = out * .pi / 180
            xy.append((200 * sin(o), 200 * cos(o)))
            let bends = RouteBends(line(xy)), at = 185.0
            XCTAssertEqual(TurnWay(degrees: bends.degrees(at: at, isRound: true)), way, "\(out)")
        }
    }

    func testTheArrowAgreesWithTheWords() {
        let bends = RouteBends(line([(0, 0), (0, 200), (100, 200)])), at = 200.0
        XCTAssertEqual(bends.way(at: at, said: "Turn right onto Bay St"), .right)
        XCTAssertEqual(bends.way(at: at, said: "Rechts abbiegen"), .right)
        // A fork that hardly bends, and a map that is not exact: then what Apple says counts.
        let straight = RouteBends(line([(0, 0), (0, 200), (2, 400)]))
        XCTAssertEqual(straight.way(at: at, said: "Keep left at the fork"), .slightLeft)
        XCTAssertEqual(straight.way(at: at, said: "Turn right onto Bay St"), .right)
        XCTAssertEqual(straight.way(at: at, said: "Take a right"), .right)
        XCTAssertEqual(straight.way(at: at, said: "Take a slight right turn onto Bay St"), .slightRight)
        XCTAssertEqual(bends.way(at: at, said: "Dismount and turn right"), .right)
        XCTAssertEqual(straight.way(at: at, said: "Continue onto Bay St"), .straight)
        XCTAssertEqual(bends.way(at: at, said: "Turn left onto Bay St"), .left, "never an arrow against the words")
        XCTAssertEqual(bends.way(at: at, said: "Make a U-turn"), .back)
        XCTAssertEqual(bends.way(at: at, said: "At the roundabout, take the third exit onto Bay St"), .right)
    }
}

/// Where each of Apple's steps is to be done.
final class RouteStepsTests: XCTestCase {
    private func line(_ xy: [(Double, Double)]) -> [Spot] { xy.map { MadeUp.spot($0.0, $0.1) } }

    /// Apple's lines lead up to what is to be done, as ci/screens.sh showed with real answers (RouteCheck).
    func testAStepIsDoneWhereItsLineEnds() {
        let steps = RouteSteps.places([
            (words: "", line: line([(0, 0), (0, 0)])),
            (words: "Turn right onto East Way", line: line([(0, 0), (0, 100)])),
            (words: "Turn left onto North Way", line: []),
            (words: "Turn left onto North Way", line: line([(0, 100), (200, 100)])),
            (words: "Arrive at the destination", line: line([(200, 100), (200, 300)])),
        ])
        XCTAssertEqual(steps, [.init(words: "Turn right onto East Way", at: MadeUp.spot(0, 100)), .init(words: "Turn left onto North Way", at: MadeUp.spot(200, 100)),
                               .init(words: "Arrive at the destination", at: MadeUp.spot(200, 300))])
        // And the arrows are those of the words.
        let route = RouteWalk(steps: steps, line: line([(0, 0), (0, 100), (200, 100), (200, 300)])), bends = RouteBends(route.line)
        XCTAssertEqual(route.stepAlong.map { TurnWay(degrees: bends.degrees(at: $0)) }, [.right, .left, .straight])
    }
}
