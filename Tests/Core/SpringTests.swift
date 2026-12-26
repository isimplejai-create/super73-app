import XCTest

final class SpringTests: XCTestCase {
    private struct Run: Decodable {
        let v0, target, k, d: Double
        let values: [Double]
    }

    func testMovesExactlyLikeTheMockup() throws {
        let runs = try CoreVectors.load("springs", as: [Run].self)
        XCTAssertEqual(runs.count, 3)
        for run in runs {
            var spring = Spring(run.v0, run.k, run.d)
            spring.t = run.target
            XCTAssertEqual(run.values.count, 120)
            for (i, expected) in run.values.enumerated() {
                let v = spring.step(1.0 / 60.0)
                XCTAssertEqual(v, expected, accuracy: 1e-9, "k \(run.k) d \(run.d) step \(i)")
                XCTAssertEqual(v, spring.v)
            }
        }
    }

    func testStartsAtRestAndSetJumpsWithoutSpeed() {
        var spring = Spring(2)
        XCTAssertEqual([spring.v, spring.t, spring.s, spring.k, spring.d], [2, 2, 0, 170, 24])
        spring.t = 5
        spring.step(0.1)
        spring.set(7)
        XCTAssertEqual([spring.v, spring.t, spring.s], [7, 7, 0])
    }

    func testNoTimeOrTimeBackwardsDoesNotMove() {
        var spring = Spring(0)
        spring.t = 1
        spring.step(0.1)
        let before = spring
        spring.step(0)
        spring.step(-1)
        spring.step(.nan)
        spring.step(.infinity)
        XCTAssertEqual(spring, before)
    }
}
