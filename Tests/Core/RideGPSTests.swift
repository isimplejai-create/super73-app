import XCTest

/// Location in the background: only during a ride, only with permission, and back to what it was afterwards.
final class RideGPSTests: XCTestCase {
    private let off = RideGPS.Setting(isInBackground: false, pauses: true)
    private let on = RideGPS.Setting(isInBackground: true, pauses: false)

    func testOnDuringARideAndBackAfterIt() {
        var gps = RideGPS(usualPauses: true)
        XCTAssertEqual(gps.update(hasRide: false, isAllowed: true, isInFront: true), off)
        XCTAssertEqual(gps.update(hasRide: true, isAllowed: true, isInFront: true), on)
        XCTAssertEqual(gps.update(hasRide: true, isAllowed: true, isInFront: false), on, "the phone is locked")
        XCTAssertEqual(gps.update(hasRide: false, isAllowed: true, isInFront: false), off, "the ride ended there")
        var other = RideGPS(usualPauses: false)
        XCTAssertFalse(other.update(hasRide: true, isAllowed: true, isInFront: true).pauses)
        XCTAssertFalse(other.update(hasRide: false, isAllowed: true, isInFront: true).pauses, "as it was otherwise")
    }

    /// iOS starts the app in the background when the bike comes near. With permission only while the app is used, location
    /// cannot begin there. It begins when the app comes to the front.
    func testARideFromBeforeWaitsForTheFront() {
        var gps = RideGPS(usualPauses: true)
        XCTAssertFalse(gps.update(hasRide: true, isAllowed: true, isInFront: false).isInBackground)
        XCTAssertTrue(gps.update(hasRide: true, isAllowed: true, isInFront: true).isInBackground)
    }

    func testPermissionTakenAwayAndGivenBack() {
        var gps = RideGPS(usualPauses: true)
        _ = gps.update(hasRide: true, isAllowed: true, isInFront: true)
        XCTAssertFalse(gps.update(hasRide: true, isAllowed: false, isInFront: false).isInBackground)
        XCTAssertFalse(gps.update(hasRide: true, isAllowed: true, isInFront: false).isInBackground, "not from the back")
        XCTAssertTrue(gps.update(hasRide: true, isAllowed: true, isInFront: true).isInBackground)
    }

    func testEveryOrderOfEverything() {
        // Ride, permission and front, each on or off, changed one or more at a time: every path of six changes.
        for order in 0..<(8 * 8 * 8 * 8 * 8 * 8) {
            var gps = RideGPS(usualPauses: true), wasOn = false, code = order
            for _ in 0..<6 {
                let ride = code & 1 != 0, allowed = code & 2 != 0, front = code & 4 != 0
                code >>= 3
                let now = gps.update(hasRide: ride, isAllowed: allowed, isInFront: front)
                if now.isInBackground != (ride && allowed && (front || wasOn)) || now.pauses == ride { return XCTFail("order \(order)") }
                wasOn = now.isInBackground
            }
        }
    }

    #if os(Linux)
    /// Setting the flag without this entry ends the app at once.
    func testTheProjectDeclaresIt() throws {
        let vectors = try XCTUnwrap(ProcessInfo.processInfo.environment["RX_VECTORS"])
        let project = try String(contentsOf: URL(fileURLWithPath: vectors + "/../../../project.yml"), encoding: .utf8)
        let after = try XCTUnwrap(project.components(separatedBy: "UIBackgroundModes:\n").dropFirst().first)
        let modes = after.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("#") }.prefix { $0.hasPrefix("- ") }
        XCTAssertEqual(Set(modes), ["- bluetooth-central", "- location"])
        XCTAssertTrue(project.contains("NSLocationWhenInUseUsageDescription"))
        XCTAssertFalse(project.contains("NSLocationAlways"), "permission while the app is used is enough")
    }
    #endif
}
