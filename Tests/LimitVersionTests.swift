import XCTest

/// Firmware r350 says its amp limit in its version number, and the assist and the lock codes accept all five.
final class LimitVersionTests: XCTestCase {
    func testTheFiveNumbersOfR350AreAccepted() {
        for n in AmpLimit.supported { XCTAssertEqual(BikeProtocol.controllerVersionStatus(UInt32(n)), .accepted(n)) }
        for n in [340, 342, 343, 344, 347, 348, 349, 355] { XCTAssertEqual(BikeProtocol.controllerVersionStatus(UInt32(n)), .other(n)) }
        XCTAssertEqual(BikeProtocol.acceptedVersions, AmpLimit.supported.union([341, 345, 346]))
        XCTAssertEqual(BikeProtocol.acceptedNames, "r341, r345, r346 or r350")
    }

    func testAKnockLeavesTheLevelAndTheLightsAlone() throws {
        for code in [1] + Array(3...11) {
            XCTAssertEqual(try BikeProtocol.controlPacket(light: nil, assist: nil, mode: code), [0, 0xD1, 0xFF, 0xFF, UInt8(code), 1, 0, 0, 0, 0])
        }
    }
}
