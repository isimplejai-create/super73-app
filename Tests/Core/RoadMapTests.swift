import XCTest

/// What the map shows, before any map is there: which way is up, when it follows, what is old, and what is drawn again.
final class RoadMapTests: XCTestCase {
    private func fix(_ t: Double, mph: Double?, course: Double?) -> GPSFix {
        GPSFix(t: t, spot: MadeUp.start, accuracy: 5, mps: mph.map { $0 / 2.236936 }, course: course)
    }

    // MARK: Heading

    func testCourseWhileMovingCompassWhenNot() {
        var h = RoadHeading()
        XCTAssertNil(h.degrees)
        h.heard(fix(0, mph: 12, course: 90), now: 0)
        XCTAssertEqual(h.degrees, 90)
        h.compass(200)
        XCTAssertEqual(h.degrees, 90, "the course counts while it is new")
        h.heard(fix(1, mph: 2.9, course: 95), now: 1)
        XCTAssertEqual(h.degrees, 200)
        h.compass(210)
        XCTAssertEqual(h.degrees, 210)
        h.heard(fix(2, mph: 3.1, course: 100), now: 2)
        XCTAssertEqual(h.degrees, 100)
    }

    func testWithoutACompassTheLastCourseStays() {
        var h = RoadHeading()
        h.heard(fix(0, mph: 12, course: 90), now: 0)
        h.heard(fix(1, mph: 0, course: 10), now: 1)
        XCTAssertEqual(h.degrees, 90, "a standing bike's course is noise")
        h.heard(fix(2, mph: nil, course: nil), now: 2)
        XCTAssertEqual(h.degrees, 90)
        h.compass(nil)
        XCTAssertEqual(h.degrees, 90)
    }

    func testAnOldCourseIsNoHeading() {
        var h = RoadHeading()
        h.heard(fix(0, mph: 12, course: 90), now: 0)
        h.compass(200)
        h.heard(fix(0, mph: 12, course: 90), now: 5)
        XCTAssertEqual(h.degrees, 200, "in a tunnel the compass is what is left")
    }

    // MARK: Old

    func testAPositionIsOldAfterFiveSeconds() {
        XCTAssertFalse(fix(10, mph: 5, course: 0).isOld(at: 14.9))
        XCTAssertTrue(fix(10, mph: 5, course: 0).isOld(at: 15))
        XCTAssertTrue(fix(10, mph: 5, course: 0).isOld(at: 900))
        XCTAssertFalse(fix(10, mph: 5, course: 0).isOld(at: 9), "the phone's clock may be a little ahead")
    }

    // MARK: Following

    func testADragStopsItAndTheButtonBringsItBack() {
        var f = MapFollow()
        XCTAssertTrue(f.isOn)
        f.moved(at: 0)
        XCTAssertFalse(f.isOn)
        f.lifted(at: 1)
        f.update(now: 500, isMoving: false)
        XCTAssertFalse(f.isOn, "standing, somebody looks at another place for as long as he likes")
        f.center()
        XCTAssertTrue(f.isOn)
    }

    func testWhileMovingItComesBackAfterTenSeconds() {
        var f = MapFollow()
        f.moved(at: 0)
        f.moved(at: 3)
        f.update(now: 30, isMoving: true)
        XCTAssertFalse(f.isOn, "the finger is still there")
        f.lifted(at: 30)
        f.update(now: 39.9, isMoving: true)
        XCTAssertFalse(f.isOn)
        f.moved(at: 39.9)
        f.lifted(at: 39.9)
        f.update(now: 41, isMoving: true)
        XCTAssertFalse(f.isOn, "counted from the last touch")
        f.update(now: 49.9, isMoving: true)
        XCTAssertTrue(f.isOn)
    }

    func testATapIsNoDrag() {
        var f = MapFollow()
        f.lifted(at: 1)
        XCTAssertTrue(f.isOn)
    }

    func testAClockThatGoesBackDoesNotKeepItAway() {
        var f = MapFollow()
        f.moved(at: 1000)
        f.lifted(at: 1000)
        f.update(now: 1, isMoving: true)
        f.update(now: 11, isMoving: true)
        XCTAssertTrue(f.isOn)
    }

    func testTheDistanceOfTwoFingersIsKeptWithinReason() {
        XCTAssertEqual(MapFollow.distance(kept: 700), 700)
        XCTAssertEqual(MapFollow.distance(kept: 90), MapFollow.usual)
        XCTAssertEqual(MapFollow.distance(kept: 80_000), MapFollow.usual)
        XCTAssertEqual(MapFollow.distance(kept: .nan), MapFollow.usual)
    }

    func testMoreRoadAheadThanBehind() {
        let center = MapFollow.center(MadeUp.start, heading: 90, distance: 1000)
        XCTAssertGreaterThan(center.lon, MadeUp.start.lon)
        XCTAssertEqual(center.lat, MadeUp.start.lat, accuracy: 1e-5)
        XCTAssertEqual(center.meters(to: MadeUp.start), 1000 * MapFollow.ahead, accuracy: 0.5)
        XCTAssertEqual(MapFollow.center(MadeUp.start, heading: nil, distance: 1000), MadeUp.start)
    }

    func testAStepOverTheGround() {
        for degrees in stride(from: 0.0, to: 360, by: 45) {
            let to = MadeUp.start.moved(300, toward: degrees)
            XCTAssertEqual(to.meters(to: MadeUp.start), 300, accuracy: 0.5)
            let x = (to.lon - MadeUp.start.lon) * cos(MadeUp.start.lat * .pi / 180), y = to.lat - MadeUp.start.lat
            let back = (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            XCTAssertEqual(cos((back - degrees) * .pi / 180), 1, accuracy: 1e-4)
        }
    }

    // MARK: No signal

    func testWithoutANetworkTheMapIsPlain() {
        var s = MapSignal()
        XCTAssertFalse(s.isPlain)
        s.network(false)
        XCTAssertTrue(s.isPlain)
        s.update(now: 1000)
        XCTAssertTrue(s.isPlain)
        s.network(true)
        XCTAssertFalse(s.isPlain)
    }

    func testAMapThatCouldNotLoadIsTriedAgain() {
        var s = MapSignal()
        s.failed(at: 0)
        XCTAssertTrue(s.isPlain)
        s.update(now: 19)
        XCTAssertTrue(s.isPlain)
        s.failed(at: 19.5)
        s.update(now: 20)
        XCTAssertFalse(s.isPlain, "later failures of the same try do not put it off")
        s.failed(at: 22)
        XCTAssertTrue(s.isPlain)
        s.network(true)
        XCTAssertFalse(s.isPlain, "a new network is worth a try at once")
        s.failed(at: 500)
        s.update(now: 1)
        s.update(now: 21)
        XCTAssertFalse(s.isPlain, "a clock that went back")
    }

    // MARK: The path

    /// What is on the map, as a map would keep it.
    private struct Board {
        var drawing = PathDrawing()
        var sheets: [[ColorRun]] = []
        var tail: [ColorRun] = []
        var made = 0

        mutating func show(_ runs: [ColorRun]) {
            let change = drawing.update(runs)
            if change.isAll { (sheets, tail) = ([], []) }
            sheets += change.sheets
            tail.removeSubrange(change.keep...)
            tail += change.pieces
            made += change.pieces.count + change.sheets.count
        }
        var spots: [Spot] { (sheets.flatMap { $0 } + tail).flatMap(\.spots) }
        /// Each step of the path in its colour, wherever it was cut.
        static func steps(_ runs: [ColorRun]) -> [String] {
            runs.flatMap { r in zip(r.spots, r.spots.dropFirst()).map { "\(r.band) \($0.lon) \($1.lon)" } }
        }
        var steps: [String] { Self.steps(sheets.flatMap { $0 } + tail) }
    }

    func testOnlyTheLastRunIsDrawnAgain() {
        var line = PathLine(), board = Board()
        for i in 0..<40 { line.add(MadeUp.point(Double(i), Double(i) * 5), amps: i < 20 ? 3 : 30) }
        board.show(line.runs)
        XCTAssertEqual(board.tail, line.runs)
        let before = board.made
        line.add(MadeUp.point(40, 200), amps: 30)
        board.show(line.runs)
        XCTAssertEqual(board.made, before + 1)
        XCTAssertEqual(board.tail, line.runs)
        board.show(line.runs)
        XCTAssertEqual(board.made, before + 1, "nothing new, nothing drawn")
        line.add(MadeUp.point(41, 205), amps: nil)
        board.show(line.runs)
        XCTAssertEqual(board.made, before + 2)
        XCTAssertEqual(board.tail.last?.band, AmpBand.none)
    }

    func testALongRideStaysOnTheMapAndEachStepCostsLittle() {
        var line = PathLine(), board = Board()
        for i in 0..<20_000 {
            // Colours that change every few seconds, a long even stretch, and gaps.
            let amps: Double? = i > 5000 && i < 9000 ? 10 : [3.0, 10, 20, 30, 50, nil][i / 4 % 6]
            line.add(MadeUp.point(Double(i), Double(i) * 4, brk: i % 1777 == 0), amps: amps)
            if i % 50 == 0 || i > 19_900 {
                let before = board.made
                board.show(line.runs)
                if i > 19_900 { XCTAssertLessThanOrEqual(board.made - before, 3) }
            }
        }
        board.show(line.runs)
        XCTAssertEqual(board.steps, Board.steps(line.runs), "no step is lost, doubled or in another colour")
        XCTAssertLessThanOrEqual(board.tail.count, PathDrawing.sheet + 1)
        XCTAssertLessThan(board.sheets.count, 60)
        for piece in board.sheets.flatMap({ $0 }) + board.tail {
            XCTAssertTrue(piece.spots.count >= 2 && piece.spots.count <= PathDrawing.longest)
        }
    }

    func testThePartFromBeforeAndANewRideAreDrawnFromTheStart() {
        var line = PathLine(), board = Board()
        for i in 0..<10 { line.add(MadeUp.point(Double(i), Double(i) * 5), amps: 3) }
        board.show(line.runs)
        let old = RidePath(tripID: UUID(), points: (0..<10).map { MadeUp.point(Double($0), Double($0) * 5 - 500) })
        line.put(before: old, samples: [])
        board.show(line.runs)
        XCTAssertEqual(board.steps, Board.steps(line.runs))
        board.show([])
        XCTAssertTrue(board.steps.isEmpty)
        var next = PathLine()
        for i in 0..<30 { next.add(MadeUp.point(Double(i), Double(i) * 5 + 9000), amps: 30) }
        board.show(next.runs)
        XCTAssertEqual(board.steps, Board.steps(next.runs))
    }

    func testThePartFromBeforeComesLate() {
        // More than a sheet is finished already when the part from before the app was closed has been read.
        var line = PathLine(), board = Board()
        for i in 0..<400 { line.add(MadeUp.point(Double(i), Double(i) * 5), amps: i / 2 % 2 == 0 ? 3 : 30) }
        board.show(line.runs)
        XCTAssertFalse(board.sheets.isEmpty)
        line.put(before: RidePath(tripID: UUID(), points: (0..<10).map { MadeUp.point(Double($0), Double($0) * 5 - 500) }), samples: [])
        board.show(line.runs)
        XCTAssertEqual(board.steps, Board.steps(line.runs))
    }

    // MARK: All of a route or a path

    func testTheWholeRouteWhileStandingAndTheBikeAgainWhenItMoves() {
        var follow = MapFollow()
        follow.look(at: 10)
        XCTAssertFalse(follow.isOn)
        follow.update(now: 500, isMoving: false)
        XCTAssertFalse(follow.isOn, "it stays for as long as the bike stands")
        follow.update(now: 501, isMoving: true)
        XCTAssertTrue(follow.isOn)
        follow.look(at: 505)
        follow.update(now: 506, isMoving: true)
        XCTAssertTrue(follow.isOn, "and not for ten seconds more when it rides")
        // A finger on it makes it a map that somebody moved.
        follow.look(at: 510)
        follow.moved(at: 511)
        follow.lifted(at: 512)
        follow.update(now: 513, isMoving: true)
        XCTAssertFalse(follow.isOn)
        follow.update(now: 522, isMoving: true)
        XCTAssertTrue(follow.isOn)
    }

    func testAFrameHoldsAllOfIt() {
        let view = MapFrame.View(width: 402, height: 294, top: 40, side: 50, bottom: 60)
        let sets = [[MadeUp.spot(0), MadeUp.spot(4000, 300), MadeUp.spot(2000, -700)], [MadeUp.spot(0), MadeUp.spot(100, 6000)],
                    [MadeUp.spot(-900, 20), MadeUp.spot(900, -20)]]
        for spots in sets {
            let frame = MapFrame(spots, in: view)!
            let scale = view.height / (frame.distance * MapFrame.sees)   // points in a metre
            for s in spots {
                let up = MadeUp.start.meters(to: Spot(lat: s.lat, lon: MadeUp.start.lon)) * (s.lat < MadeUp.start.lat ? -1 : 1)
                    - MadeUp.start.meters(to: Spot(lat: frame.center.lat, lon: MadeUp.start.lon)) * (frame.center.lat < MadeUp.start.lat ? -1 : 1)
                let side = Spot(lat: frame.center.lat, lon: s.lon).meters(to: frame.center)
                XCTAssertLessThanOrEqual(side * scale, view.width / 2 - view.side + 1)
                let y = view.height / 2 - up * scale
                XCTAssertTrue(y >= view.top - 1 && y <= view.height - view.bottom + 1, "\(y)")
            }
        }
    }

    func testAFrameOfOnePlaceIsNotATinyOne() {
        let view = MapFrame.View(width: 402, height: 294, top: 0, side: 0, bottom: 0)
        XCTAssertGreaterThanOrEqual(MapFrame([MadeUp.start], in: view)!.distance, 400)
        XCTAssertNil(MapFrame([], in: view))
        XCTAssertNil(MapFrame([MadeUp.start], in: .init(width: 0, height: 0, top: 0, side: 0, bottom: 0)))
        // A view too small for its own margins still gets something sane.
        XCTAssertTrue(MapFrame([MadeUp.start, MadeUp.spot(500)], in: .init(width: 80, height: 60, top: 40, side: 50, bottom: 60))!.distance.isFinite)
    }

    // MARK: Colours

    /// Blue, light blue-green, yellow, orange, red: more amps look hotter.
    func testMoreAmpsLookHotter() {
        func hue(_ c: SIMD3<Float>) -> Double {
            let (r, g, b) = (Double(c.x), Double(c.y), Double(c.z))
            let high = max(r, g, b), wide = high - min(r, g, b)
            let h = high == r ? (g - b) / wide : high == g ? 2 + (b - r) / wide : 4 + (r - g) / wide
            return (h * 60 + 360).truncatingRemainder(dividingBy: 360)
        }
        let hues = heat.map(hue)
        for (h, want) in zip(hues, [205.0...230, 165...185, 45...60, 22...36, 0...8]) { XCTAssertTrue(want.contains(h), "\(h)") }
        XCTAssertEqual(hues, hues.sorted(by: >))
        // No reading is grey, and nothing else is.
        for band in AmpBand.allCases {
            let c = BladeInk.band(band), spread = max(c.x, c.y, c.z) - min(c.x, c.y, c.z)
            if band == .none { XCTAssertLessThan(spread, 0.1) } else { XCTAssertGreaterThan(spread, 0.4) }
        }
    }

    func testThePathIsSeenOnBothMaps() {
        for c in AmpBand.allCases.map(BladeInk.band) {
            XCTAssertGreaterThanOrEqual(Contrast.ratio(c, BladeInk.mapDark), 3, "on the dark map")
            XCTAssertGreaterThanOrEqual(Contrast.ratio(c, SIMD3(0, 0, 0)), 4.5, "beside its black edge, on satellite too")
        }
    }

    func testNeighboursDifferAlsoWithoutRedAndGreen() {
        for (a, b) in zip(heat, heat.dropFirst()) { XCTAssertGreaterThanOrEqual(Contrast.ratio(a, b), 1.5, "in brightness") }
        // How it looks without the cones for red, or for green (Machado and others, 2009, at full strength).
        let without: [[SIMD3<Double>]] = [
            [SIMD3(0.152286, 1.052583, -0.204868), SIMD3(0.114503, 0.786281, 0.099216), SIMD3(-0.003882, -0.048116, 1.051998)],
            [SIMD3(0.367322, 0.860646, -0.227968), SIMD3(0.280085, 0.672501, 0.047413), SIMD3(-0.011820, 0.042940, 0.968881)],
        ]
        func seen(_ c: SIMD3<Float>, _ m: [SIMD3<Double>]) -> SIMD3<Double> {
            func linear(_ v: Float) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            let l = SIMD3(linear(c.x), linear(c.y), linear(c.z))
            func gamma(_ r: SIMD3<Double>) -> Double {
                let v = min(1, max(0, (r * l).sum()))
                return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
            }
            return SIMD3(gamma(m[0]), gamma(m[1]), gamma(m[2]))
        }
        let all = heat + [BladeInk.band(.none)]
        for m in without {
            for (i, a) in all.enumerated() {
                for (j, b) in all.enumerated() where j > i {
                    let d = seen(a, m) - seen(b, m)
                    XCTAssertGreaterThan((d * d).sum().squareRoot(), j == i + 1 && j < 5 ? 0.25 : 0.15, "\(i) and \(j)")
                }
            }
        }
    }

    private var heat: [SIMD3<Float>] { AmpBand.allCases.filter { $0 != .none }.map(BladeInk.band) }

    // MARK: The next turn

    func testAnArrowForEachBend() {
        for (degrees, way) in [(0.0, TurnWay.straight), (15, .straight), (-15, .straight), (45, .slightRight), (-45, .slightLeft),
                               (90, .right), (-90, .left), (150, .sharpRight), (-150, .sharpLeft), (180, .back), (-180, .back),
                               (270, .left), (-270, .right), (360, .straight), (720, .straight)] {
            XCTAssertEqual(TurnWay(degrees: degrees), way, "\(degrees)")
        }
        XCTAssertEqual(TurnWay(degrees: .nan), .straight)
    }

    func testDistancesAreShortWords() {
        for (meters, mph, kmh) in [(0.0, "0 ft", "0 m"), (12, "40 ft", "10 m"), (76, "250 ft", "80 m"), (150, "500 ft", "150 m"),
                                   (161, "0.1 mi", "150 m"), (300, "0.2 mi", "300 m"), (1609, "1.0 mi", "1.6 km"),
                                   (20_000, "12 mi", "20 km"), (980, "0.6 mi", "1.0 km")] {
            XCTAssertEqual(NextTurn.distance(meters, isMetric: false), mph, "\(meters)")
            XCTAssertEqual(NextTurn.distance(meters, isMetric: true), kmh, "\(meters)")
        }
        XCTAssertEqual(NextTurn.distance(-5, isMetric: true), "0 m")
    }

    func testTheTurnIsOneLine() {
        for width in [375.0, 402] {
            let used = ScreenGrid.margin + 44 + 10 + FontWidths.width("0.2 mi", 40, "SemiBold") + 14
            XCTAssertLessThanOrEqual(used + FontWidths.width("Acres Road", 26, "SemiBold") + ScreenGrid.margin, width)
        }
    }
}
