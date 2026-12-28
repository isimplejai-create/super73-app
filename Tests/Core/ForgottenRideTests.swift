import XCTest

/// A ride that nobody ended. It ends 24 hours after the bike was last ridden, and never while it is being ridden.
final class ForgottenRideTests: XCTestCase {
    /// A phone with three clocks: the app's own, which begins with the app, the one since the phone was switched on, and the
    /// one on the wall, which somebody can set.
    private struct Phone {
        var ride: Trip
        var rest: ForgottenRide
        var now = 0.0, boot = 50_000.0
        var wall = Date(timeIntervalSince1970: 1_780_000_000)
        var linked = true, busy = false
        var bike: Double? = 0, gps: Double? = 0
        /// When it ended, on the clock of the test.
        var over: Trip?
        var passed = 0.0

        init() {
            ride = Trip(start: wall, socStart: 90)
            rest = ForgottenRide(ride, now: now, wall: wall, sinceBoot: boot)
        }

        mutating func look() {
            guard over == nil else { return }
            over = rest.update(ride, now: now, wall: wall, sinceBoot: boot, isLinked: linked, bikeMph: bike, gpsMph: gps, isBusy: busy)
        }

        mutating func go(_ seconds: Double, step: Double = 1) {
            for _ in 0..<Int((seconds / step).rounded()) {
                now += step; boot += step; passed += step
                wall += step
                if let bike, bike > 0 { ride.meters += bike * step * 0.447 }
                look()
            }
        }

        /// The app is closed for so long, and starts again. A phone that is switched off meanwhile begins to count anew.
        mutating func closed(_ seconds: Double, set: Double = 0, reboot: Double? = nil) {
            let kept = try! JSONEncoder().encode(rest)
            wall += seconds + set
            passed += seconds
            boot = reboot ?? boot + seconds
            now = 0
            rest = ForgottenRide(ride, saved: kept, now: now, wall: wall, sinceBoot: boot)
            // The first look comes before Bluetooth and GPS have said anything.
            let was = (linked, bike, gps)
            (linked, bike, gps) = (false, nil, nil)
            look()
            (linked, bike, gps) = was
        }
    }

    private let hour = 3600.0

    func testItEnds24HoursAfterTheBikeWasLastRidden() {
        var phone = Phone()
        phone.bike = 15
        phone.go(1800)
        let ridden = phone.wall, meters = phone.ride.meters
        phone.bike = 0
        phone.go(23 * hour + 59 * 60, step: 10)
        XCTAssertNil(phone.over, "23 h 59 min")
        phone.go(50)
        XCTAssertNil(phone.over)
        phone.go(10)
        XCTAssertEqual(phone.over?.end, ridden, "24 h: its end is the last riding, not a day later")
        XCTAssertEqual(phone.over?.meters, meters)
        XCTAssertEqual(phone.over?.id, phone.ride.id)
    }

    func testALongRideIsNotCountedFromItsStart() {
        var phone = Phone()
        phone.bike = 15
        phone.go(40 * hour, step: 10)
        XCTAssertNil(phone.over)
    }

    func testARideThatNeverMovedCountsFromItsStart() {
        var phone = Phone()
        phone.go(24 * hour - 1, step: 1)
        XCTAssertNil(phone.over)
        phone.go(1)
        XCTAssertEqual(phone.over?.end, phone.ride.start)
        XCTAssertEqual(phone.over?.duration, 0)
    }

    func testItsNumbersAreThoseOfTheLastRiding() {
        var phone = Phone()
        phone.bike = 15
        phone.ride.maxSpeedMps = 9
        phone.ride.socEnd = 71
        phone.go(600)
        let meters = phone.ride.meters
        phone.bike = nil
        phone.linked = false
        phone.go(601)
        // Home in a car, and charged over night.
        phone.gps = 60
        phone.ride.meters += 40_000
        phone.ride.maxSpeedMps = 30
        phone.ride.socEnd = 100
        phone.go(24 * hour, step: 10)
        XCTAssertEqual(phone.over?.meters, meters)
        XCTAssertEqual(phone.over?.maxSpeedMps, 9)
        XCTAssertEqual(phone.over?.socEnd, 71)
    }

    // MARK: Clocks

    func testAClockThatIsSetEndsNothing() {
        for set in [30 * hour, -30 * hour, hour, -hour] {
            var phone = Phone()
            phone.bike = 15
            phone.go(600)
            phone.wall += set
            phone.go(600)
            XCTAssertNil(phone.over, "\(set)")
            phone.bike = 0
            phone.go(5)
            phone.wall += set
            phone.go(23 * hour, step: 10)
            XCTAssertNil(phone.over, "standing, \(set)")
            phone.go(2 * hour, step: 10)
            XCTAssertNotNil(phone.over, "and it still ends, \(set)")
        }
    }

    func testAClockThatWasSetWhileTheAppWasClosedEndsNothing() {
        for set in [10 * hour, -10 * hour] {
            var phone = Phone()
            phone.bike = 15
            phone.go(600)
            phone.closed(20 * hour, set: set)
            XCTAssertNil(phone.over, "\(set)")
            phone.closed(4 * hour + 1, set: set)
            XCTAssertNotNil(phone.over, "24 h really passed, \(set)")
        }
    }

    func testAClockFarInThePastEndsNothing() {
        // Switched off, and the clock is before the last riding: nobody knows how long it was. It counts from now.
        var phone = Phone()
        phone.bike = 15
        phone.go(600)
        phone.closed(hour, set: -90 * hour, reboot: 60)
        XCTAssertNil(phone.over)
        phone.bike = 0
        phone.go(24 * hour + 10, step: 10)
        XCTAssertNotNil(phone.over)
        XCTAssertGreaterThanOrEqual(phone.over!.duration, 0)
    }

    func testDaylightSavingChangesNothing() {
        // Both changes of 2026 in a zone that has them. What counts are seconds, and not what the clock on the wall shows.
        for day in [DateComponents(year: 2026, month: 3, day: 29), DateComponents(year: 2026, month: 10, day: 25)] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Europe/Dublin")!
            var phone = Phone()
            phone.wall = calendar.date(from: day)!.addingTimeInterval(-6 * hour)
            phone.ride.start = phone.wall
            phone.bike = 15
            phone.go(60)
            let ridden = phone.wall
            phone.bike = 0
            phone.go(24 * hour - 60, step: 10)
            XCTAssertNil(phone.over)
            phone.go(60)
            XCTAssertEqual(phone.over?.end, ridden)
        }
    }

    // MARK: Closed

    func testAfter30HoursClosedItEndsAtTheStart() {
        for reboot in [nil, 40.0, 8 * hour] {
            var phone = Phone()
            phone.bike = 15
            phone.go(600)
            let ridden = phone.wall
            phone.closed(30 * hour, reboot: reboot)
            XCTAssertEqual(phone.over?.end, ridden, "\(reboot ?? -1)")
        }
    }

    func testAfterAShortTimeClosedItGoesOnCounting() {
        var phone = Phone()
        phone.bike = 15
        phone.go(600)
        phone.bike = 0
        phone.go(10 * hour, step: 10)
        phone.closed(10 * hour)
        XCTAssertNil(phone.over)
        phone.go(4 * hour - 10, step: 10)
        XCTAssertNil(phone.over)
        phone.go(20)
        XCTAssertNotNil(phone.over)
    }

    func testWhatWasSavedForAnotherRideDoesNotCount() {
        let phone = Phone()
        let other = try! JSONEncoder().encode(ForgottenRide(Trip(start: phone.wall - 90 * hour), now: 0, wall: phone.wall - 90 * hour, sinceBoot: 0))
        for kept in [other, Data("{}".utf8), nil] {
            // A ride of an app that did not save this yet: it may have been ridden a minute ago.
            var rest = ForgottenRide(phone.ride, saved: kept, now: 0, wall: phone.wall + 30 * hour, sinceBoot: 9)
            XCTAssertNil(rest.update(phone.ride, now: 1, wall: phone.wall + 30 * hour, sinceBoot: 10, isLinked: false, bikeMph: nil, gpsMph: nil, isBusy: false))
            XCTAssertNotNil(rest.update(phone.ride, now: 24 * hour + 1, wall: phone.wall + 54 * hour, sinceBoot: 10, isLinked: false, bikeMph: nil, gpsMph: nil, isBusy: false))
        }
    }

    // MARK: Who is riding

    func testABluetoothDropInTheMiddleIsNoEnd() {
        var phone = Phone()
        phone.bike = 15
        phone.gps = 15
        phone.go(3 * hour, step: 10)
        (phone.linked, phone.bike) = (false, nil)
        phone.go(2 * hour, step: 10)
        (phone.linked, phone.bike) = (true, 15)
        phone.go(23 * hour, step: 10)
        XCTAssertNil(phone.over)
    }

    /// Another app takes the display a minute into the ride, and the rider goes on for an hour.
    func testALinkThatIsLostForGoodDoesNotEndTheNumbers() {
        var phone = Phone()
        (phone.bike, phone.gps) = (15, 15)
        phone.go(60)
        (phone.linked, phone.bike) = (false, nil)
        for _ in 0..<3600 {
            phone.ride.meters += 8.9
            phone.go(1)
        }
        // Lights and shops on the way, each shorter than 10 minutes.
        for _ in 0..<3 {
            phone.gps = 0
            phone.go(590)
            phone.gps = 15
            phone.go(60)
        }
        let ridden = phone.wall, meters = phone.ride.meters
        phone.gps = 0
        phone.go(24 * hour, step: 10)
        XCTAssertEqual(phone.over?.end, ridden)
        XCTAssertEqual(phone.over?.meters, meters)
        XCTAssertGreaterThan(meters, 32_000)
    }

    /// Also when the app was closed in between: what counts is when the bike was last ridden.
    func testTheTenMinutesGoOnWhileTheAppIsClosed() {
        for (closed, counts) in [(300.0, true), (700, false)] {
            var phone = Phone()
            phone.bike = 15
            phone.go(60)
            let ridden = phone.wall
            (phone.linked, phone.bike, phone.gps) = (false, nil, 15)
            phone.closed(closed)
            phone.go(60)
            let last = phone.wall
            phone.gps = 0
            phone.go(24 * hour, step: 10)
            XCTAssertEqual(phone.over?.end, counts ? last : ridden, "\(closed)")
        }
    }

    /// The display's speed is read from a field that nobody has seen on the bike yet. It can be 0 all the time.
    func testGPSCountsUntilTheBikesOwnSpeedHasBeenRight() {
        var phone = Phone()
        (phone.bike, phone.gps) = (0, 20)
        for _ in 0..<3600 {
            phone.ride.meters += 8.9
            phone.go(1)
        }
        let ridden = phone.wall
        phone.gps = 0
        phone.go(24 * hour, step: 10)
        XCTAssertEqual(phone.over?.end, ridden)
        XCTAssertGreaterThan(phone.over?.meters ?? 0, 32_000)
    }

    /// What the build before this one saved says nothing about the bike's own speed. Then GPS counts until it is known.
    func testTheOlderSavedFormIsStillRead() throws {
        var phone = Phone()
        phone.bike = 15
        phone.go(600)
        let ridden = phone.wall
        var kept = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(phone.rest)) as? [String: Any])
        XCTAssertGreaterThan(kept.count, 3, "the new fact is saved with the rest")
        kept = kept.filter { ["last", "sinceBoot", "hasBike"].contains($0.key) }
        let old = try JSONSerialization.data(withJSONObject: kept)
        var rest = ForgottenRide(phone.ride, saved: old, now: 0, wall: phone.wall + 30 * hour, sinceBoot: phone.boot + 30 * hour)
        let over = rest.update(phone.ride, now: 0, wall: phone.wall + 30 * hour, sinceBoot: phone.boot + 30 * hour, isLinked: false,
                               bikeMph: nil, gpsMph: nil, isBusy: false)
        XCTAssertEqual(over?.end, ridden)
    }

    func testAPhoneInACarDoesNotKeepItAlive() {
        var phone = Phone()
        phone.bike = 15
        phone.gps = 15
        phone.go(600)
        let ridden = phone.wall
        (phone.linked, phone.bike, phone.gps) = (false, nil, 0)
        phone.go(610, step: 10)
        phone.gps = 45
        phone.go(24 * hour, step: 10)
        XCTAssertEqual(phone.over?.end, ridden)
        // Also after the app was closed in between.
        var again = Phone()
        again.bike = 15
        again.go(600)
        (again.linked, again.bike, again.gps) = (false, nil, 45)
        again.closed(hour)
        again.go(23 * hour + 10, step: 10)
        XCTAssertNotNil(again.over)
    }

    func testABikeInACarThatIsSwitchedOnIsNotRidden() {
        for closed in [false, true] {
            var phone = Phone()
            phone.bike = 15
            phone.go(10)
            let ridden = phone.wall
            phone.bike = 0
            phone.gps = 45
            if closed { phone.closed(5) }
            phone.go(24 * hour, step: 10)
            XCTAssertEqual(phone.over?.end, ridden, "the bike itself says 0, and it has shown that it can say more")
        }
    }

    func testWithoutTheBikesOwnSpeedGPSCountsWhileItIsConnected() {
        var phone = Phone()
        (phone.bike, phone.gps) = (nil, 15)
        phone.go(30 * hour, step: 10)
        XCTAssertNil(phone.over, "the phone is on the bike, so the bike moves")
    }

    func testARideWithoutTheBikeUsesGPS() {
        var phone = Phone()
        (phone.linked, phone.bike, phone.gps) = (false, nil, 12)
        phone.go(30 * hour, step: 10)
        XCTAssertNil(phone.over)
        phone.gps = 3
        phone.go(24 * hour, step: 10)
        XCTAssertNotNil(phone.over)
    }

    func testWalkingSpeedIsNotRiding() {
        var phone = Phone()
        phone.bike = 3
        phone.go(24 * hour, step: 10)
        XCTAssertNotNil(phone.over)
    }

    func testNotWhileTheAssistOrALockCodeRuns() {
        var phone = Phone()
        phone.busy = true
        phone.go(30 * hour, step: 10)
        XCTAssertNil(phone.over)
        phone.busy = false
        phone.go(10)
        XCTAssertNotNil(phone.over)
    }

    func testARideThatIsRiddenAgainInTheLastMomentGoesOn() {
        var phone = Phone()
        phone.go(30)
        phone.busy = true
        phone.go(26 * hour, step: 10)
        phone.bike = 9
        phone.busy = false
        phone.go(10)
        phone.bike = 0
        phone.go(hour)
        XCTAssertNil(phone.over)
    }

    // MARK: What is kept

    func testTheRideIsStillReadByBuild8() throws {
        var phone = Phone()
        phone.bike = 15
        phone.go(600)
        phone.bike = 0
        phone.go(24 * hour, step: 10)
        let data = try JSONEncoder().encode([try XCTUnwrap(phone.over)])
        let one = try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.first)
        XCTAssertEqual(Set(one.keys).subtracting(["id", "start", "end", "meters", "maxSpeedMps", "socStart", "socEnd", "secondsByAssist"]), [])
        XCTAssertNotNil(one["end"])
    }

    func testItIsSavedNowAndThenAndNotWithEverySecond() {
        var phone = Phone(), writes = 0
        phone.bike = 15
        for _ in 0..<3600 {
            phone.go(1)
            if phone.rest.isDue(now: phone.now) { writes += 1 }
        }
        XCTAssertTrue((100...125).contains(writes), "\(writes)")
        phone.bike = 0
        phone.go(60)
        _ = phone.rest.isDue(now: phone.now)
        for _ in 0..<600 {
            phone.go(1)
            XCTAssertFalse(phone.rest.isDue(now: phone.now), "nothing new")
        }
    }
}
