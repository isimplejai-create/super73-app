import XCTest

/// When the riding page is there, and what it offers.
final class RoadRuleTests: XCTestCase {
    /// The page together with the speeds that move it, as the app joins them.
    private struct Road {
        var watch = RideWatch(), page = RoadPageRule(), now = 0.0
        var linked = true, blocked = false, destination = false, sending = false

        mutating func go(_ seconds: Double, mph: Double?) {
            for _ in 0..<Int(seconds * 2) {
                now += 0.5
                if let mph { watch.gps(mps: mph / 2.236936, at: now) }
                look()
            }
        }

        mutating func look() {
            watch.update(now: now, linked: linked, blocked: blocked)
            page.update(now: now, mph: watch.speed(at: now)?.mph, isRiding: watch.isRiding, isLeft: watch.isLeft,
                        hasDestination: destination, isBlocked: blocked, isSending: sending)
        }

        mutating func hold() {
            watch.touch(isDown: true, at: now)
            now += 1
            look()
        }

        mutating func open() {
            page.open()
            look()
        }

        mutating func back() {
            page.leave()
            look()
        }
    }

    func testItComesAndGoesByItselfAsTheRidingScreenDid() {
        var road = Road()
        road.go(2, mph: 0)
        XCTAssertFalse(road.page.isOpen)
        road.go(0.5, mph: 12)
        XCTAssertTrue(road.page.isOpen)
        XCTAssertFalse(road.page.showsBack)
        XCTAssertFalse(road.page.isParked)
        road.go(2.5, mph: 0)
        XCTAssertTrue(road.page.isOpen)
        road.go(1.5, mph: 0)
        XCTAssertFalse(road.page.isOpen)
        road.linked = false
        road.go(5, mph: 12)
        XCTAssertFalse(road.page.isOpen, "a walk is no ride")
    }

    func testOpenedByHandItStaysAndOffersTheWayBack() {
        var road = Road()
        road.go(4, mph: 0)
        road.open()
        XCTAssertTrue(road.page.isOpen && road.page.showsBack && road.page.isParked)
        road.go(1, mph: 15)
        XCTAssertTrue(road.page.isOpen)
        XCTAssertFalse(road.page.showsBack || road.page.isParked)
        road.go(2, mph: 0)
        XCTAssertFalse(road.page.isParked, "a short stop")
        road.go(30, mph: 0)
        XCTAssertTrue(road.page.isOpen && road.page.showsBack && road.page.isParked)
        road.back()
        XCTAssertFalse(road.page.isOpen)
        road.go(10, mph: 0)
        XCTAssertFalse(road.page.isOpen)
        road.go(1, mph: 15)
        XCTAssertTrue(road.page.isOpen, "the next ride brings it again")
        road.go(4, mph: 0)
        XCTAssertFalse(road.page.isOpen, "by itself this time, so it goes by itself")
    }

    func testWithADestinationItStaysAtARedLightAndAfterArriving() {
        var road = Road()
        road.destination = true
        road.go(4, mph: 0)
        XCTAssertFalse(road.page.isOpen, "a destination alone opens nothing")
        road.go(2, mph: 15)
        road.go(20, mph: 0)
        XCTAssertTrue(road.page.isOpen && road.page.isParked)
        road.destination = false
        road.go(20, mph: 0)
        XCTAssertTrue(road.page.isOpen, "putting the destination away must not take the page out of somebody's hand")
        road.back()
        XCTAssertFalse(road.page.isOpen)
    }

    func testHoldingLeavesItHoweverItWasOpened() {
        for byHand in [false, true] {
            var road = Road()
            road.go(4, mph: 0)
            if byHand { road.open() }
            road.destination = true
            road.go(5, mph: 15)
            road.hold()
            XCTAssertFalse(road.page.isOpen)
            road.go(20, mph: 15)
            XCTAssertFalse(road.page.isOpen, "not again before it has stood")
            // By hand it can be had again, and then there is a button to leave, because holding does not count.
            road.open()
            road.go(5, mph: 15)
            XCTAssertTrue(road.page.isOpen && road.page.showsBack)
            XCTAssertFalse(road.page.isParked, "no search and no list while moving")
            road.back()
            XCTAssertFalse(road.page.isOpen)
            road.go(4, mph: 0)
            road.go(1, mph: 15)
            XCTAssertTrue(road.page.isOpen)
            XCTAssertFalse(road.page.showsBack)
        }
    }

    /// Somebody stops, chooses a limit, and the page must not go before the codes are out. Every other way out is as it was.
    func testItDoesNotGoWhileTheLimitIsSent() {
        var road = Road()
        road.go(2, mph: 15)
        road.sending = true
        road.go(6, mph: 0)
        XCTAssertTrue(road.page.isOpen && road.page.showsBack)
        road.sending = false
        road.go(0.5, mph: 0)
        XCTAssertFalse(road.page.isOpen)
        // It opens nothing.
        road.sending = true
        road.go(4, mph: 0)
        XCTAssertFalse(road.page.isOpen)
        // By hand.
        road.go(2, mph: 15)
        road.go(4, mph: 0)
        road.back()
        XCTAssertFalse(road.page.isOpen)
        // Held for a second while it moves.
        road.go(2, mph: 15)
        road.hold()
        XCTAssertFalse(road.page.isOpen)
        // The wheelie screen.
        road.go(4, mph: 0)
        road.go(2, mph: 15)
        XCTAssertTrue(road.page.isOpen)
        road.blocked = true
        road.look()
        XCTAssertFalse(road.page.isOpen)
    }

    func testTheWheelieScreenTakesItAway() {
        var road = Road()
        road.go(4, mph: 0)
        road.open()
        road.blocked = true
        road.look()
        XCTAssertFalse(road.page.isOpen || road.page.showsBack || road.page.isParked)
        road.open()
        XCTAssertFalse(road.page.isOpen, "never over STOP")
        road.go(5, mph: 15)
        XCTAssertFalse(road.page.isOpen)
        road.blocked = false
        road.go(0.5, mph: 0)
        XCTAssertFalse(road.page.isOpen)
    }

    func testWithoutAnySpeedThereIsAWayOut() {
        var road = Road()
        road.go(4, mph: 0)
        road.open()
        road.go(2, mph: 15)
        road.go(29, mph: nil)
        XCTAssertFalse(road.page.showsBack, "a tunnel")
        road.go(3, mph: nil)
        XCTAssertTrue(road.page.isOpen && road.page.showsBack && road.page.isParked)
        var fresh = Road()
        fresh.open()
        XCTAssertTrue(fresh.page.isOpen && fresh.page.isParked, "location is off")
    }
}
