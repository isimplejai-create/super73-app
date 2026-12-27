import XCTest

/// What lies over the bike, and what that means for the drawing, the riding screen and a deleted ride.
final class WhereaboutsTests: XCTestCase {
    // MARK: The wheelie screen

    func testWheelieScreenTakesTheDrawingAway() {
        for p in Place.allCases {
            var here = Whereabouts()
            here.go(p)
            XCTAssertEqual(here.hasScene, p != .wheelie, p.rawValue)
            XCTAssertEqual(here.blocksRiding, p == .wheelie, p.rawValue)
            XCTAssertEqual(here.sceneRests, p == .wheelie, "\(p.rawValue): rides and controller are places on the living bike")
        }
    }

    func testRidingScreenCannotCoverTheWheelieScreen() {
        var watch = RideWatch(), here = Whereabouts()
        watch.gps(mps: 12, at: 10)
        XCTAssertTrue(watch.update(now: 10, linked: true, blocked: here.blocksRiding), "27 mph on the bike")
        here.go(.wheelie)
        for now in [10.1, 11, 12] {
            watch.gps(mps: 12, at: now)
            XCTAssertFalse(watch.update(now: now, linked: true, blocked: here.blocksRiding), "27 mph beside STOP")
        }
        here.go(.bike)
        XCTAssertTrue(watch.update(now: 12.1, linked: true, blocked: here.blocksRiding))
    }

    func testNothingLiesOverTheWheelieScreen() {
        var here = Whereabouts()
        here.go(.wheelie)
        here.open(.diagnostics)
        here.show(.settings)
        XCTAssertNil(here.page)
        XCTAssertNil(here.panel)
    }

    // MARK: Lists and pages

    func testListBelongsToItsPlace() {
        var here = Whereabouts()
        here.show(.rides)
        XCTAssertEqual(here.place, .rides)
        XCTAssertEqual(here.panel, .rides)
        XCTAssertFalse(here.sceneRests, "the drawing goes on behind a list")
        here.show(.settings)
        XCTAssertEqual(here.place, .controller)
        here.go(.controller)
        XCTAssertEqual(here.panel, .settings, "the drawing tells where it is with every frame it likes")
        here.go(.power)
        XCTAssertNil(here.panel)
    }

    func testPageComesBackToWhereItWasOpened() {
        var here = Whereabouts()
        here.open(.parkLock)
        XCTAssertTrue(here.sceneRests, "nothing of the drawing can be seen")
        XCTAssertTrue(here.hasScene)
        here.closePage()
        XCTAssertEqual(here, Whereabouts())
        here.show(.settings)
        here.open(.wheelieSettings)
        here.closePage()
        XCTAssertEqual(here.panel, .settings)
    }

    func testRidingClearsEverythingButThePlace() {
        var here = Whereabouts()
        here.show(.rides)
        here.open(.key)
        here.clear()
        XCTAssertEqual(here.place, .rides)
        XCTAssertNil(here.panel)
        XCTAssertNil(here.page)
    }

    // MARK: A deleted ride

    func testDeletedRideWaitsFiveSeconds() {
        var bin = RideBin()
        let a = UUID(), b = UUID()
        XCTAssertFalse(bin.isOver(at: 1e9), "nothing is waiting")
        bin.put(a, now: 100)
        XCTAssertFalse(bin.isOver(at: 104.9))
        XCTAssertTrue(bin.isOver(at: 105))
        bin.put(b, now: 104)
        XCTAssertFalse(bin.isOver(at: 108.9), "one more ride, and both wait on")
        XCTAssertEqual(bin.rides, [a, b])
        XCTAssertEqual(bin.empty(), [a, b])
        XCTAssertEqual(bin.rides, [])
        XCTAssertEqual(bin.empty(), [])
    }

    func testUndoBringsAllOfThemBack() {
        var bin = RideBin()
        bin.put(UUID(), now: 1)
        bin.put(UUID(), now: 2)
        bin.undo()
        XCTAssertEqual(bin.empty(), [])
        XCTAssertFalse(bin.isOver(at: 1e9))
    }

    func testAClockThatWentBackDoesNotKeepARideForever() {
        var bin = RideBin()
        bin.put(UUID(), now: 1000)
        XCTAssertTrue(bin.isOver(at: 3))
    }
}
