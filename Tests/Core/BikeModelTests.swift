import Foundation
import XCTest

final class BikeModelTests: XCTestCase {
    private struct Bike: Decodable {
        struct Sweep: Decodable {
            let points: [[Double]]
            let radii: [Double]
            let part, kind: Int
            let width, light: Double
            let closed: Bool
        }
        let lineCount, triangleCount: Int
        let lines, triangles: String
        let sweeps: [Sweep]
        let wire: [[Double]]
    }

    private struct Matrices: Decodable {
        let a, b, product: [Float]
        let point, moved: [Double]
    }

    private static let mockup = Result { try CoreVectors.load("bike", as: Bike.self) }

    private func floats(_ base64: String) throws -> [Float] {
        let data = try XCTUnwrap(Data(base64Encoded: base64))
        var out = [Float](repeating: 0, count: data.count / 4)
        _ = out.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        return out
    }

    private func floats<T>(_ values: [T]) -> [Float] {
        values.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// Reports only the first wrong float: one slip in the port would otherwise report thousands.
    private func assertSame(_ got: [Float], _ expected: [Float], perItem: Int, _ what: String) {
        XCTAssertEqual(got.count, expected.count, "\(what): float count")
        if let i = zip(got, expected).enumerated().first(where: { !(abs($0.element.0 - $0.element.1) <= 1e-5) })?.offset {
            XCTFail("\(what) \(i / perItem), float \(i % perItem): \(got[i]), mockup has \(expected[i])")
        }
    }

    func testLinesGoStraightIntoAMetalBuffer() {
        XCTAssertEqual(MemoryLayout<LineInstance>.size, 64)
        XCTAssertEqual(MemoryLayout<LineInstance>.stride, 64)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.a), 0)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.b), 12)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.part), 24)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.width), 28)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.light), 32)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.kind), 36)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.color), 40)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.l0), 56)
        XCTAssertEqual(MemoryLayout<LineInstance>.offset(of: \LineInstance.l1), 60)
    }

    func testTriangleCornersGoStraightIntoAMetalBuffer() {
        XCTAssertEqual(MemoryLayout<MeshVertex>.size, 32)
        XCTAssertEqual(MemoryLayout<MeshVertex>.stride, 32)
        XCTAssertEqual(MemoryLayout<MeshVertex>.offset(of: \MeshVertex.position), 0)
        XCTAssertEqual(MemoryLayout<MeshVertex>.offset(of: \MeshVertex.normal), 12)
        XCTAssertEqual(MemoryLayout<MeshVertex>.offset(of: \MeshVertex.part), 24)
        XCTAssertEqual(MemoryLayout<MeshVertex>.offset(of: \MeshVertex.kind), 28)
    }

    func testLinesAreTheMockupsInTheSameOrder() throws {
        let mockup = try Self.mockup.get()
        XCTAssertEqual(mockup.lineCount, 5344)
        XCTAssertEqual(BikeModel.shared.lines.count, 5344)
        assertSame(floats(BikeModel.shared.lines), try floats(mockup.lines), perItem: 16, "line")
    }

    func testTrianglesAreTheMockupsInTheSameOrder() throws {
        let mockup = try Self.mockup.get()
        XCTAssertEqual(mockup.triangleCount, 6600)
        XCTAssertEqual(BikeModel.shared.triangles.count, 6600 * 3)
        assertSame(floats(BikeModel.shared.triangles), try floats(mockup.triangles), perItem: 8, "corner")
    }

    func testSweepsAreTheMockupsInTheSameOrder() throws {
        let expected = try Self.mockup.get().sweeps
        let sweeps = BikeModel.shared.sweeps
        XCTAssertEqual(expected.count, 40)
        XCTAssertEqual(sweeps.count, 40)
        for (i, (got, want)) in zip(sweeps, expected).enumerated() {
            XCTAssertEqual(got.part.rawValue, want.part, "sweep \(i)")
            XCTAssertEqual(got.kind, want.kind, "sweep \(i)")
            XCTAssertEqual(got.closed, want.closed, "sweep \(i)")
            XCTAssertEqual(got.width, want.width, "sweep \(i)")
            XCTAssertEqual(got.light, want.light, "sweep \(i)")
            XCTAssertEqual([got.radius(0), got.radius(0.5), got.radius(1)], want.radii, "sweep \(i)")
            assertPoints(got.points, want.points, "sweep \(i)")
        }
    }

    func testPowerWireIsTheMockups() throws {
        let expected = try Self.mockup.get().wire
        XCTAssertEqual(expected.count, 73)
        assertPoints(BikeModel.shared.wire, expected, "wire")
    }

    private func assertPoints(_ got: [V3], _ expected: [[Double]], _ what: String) {
        XCTAssertEqual(got.count, expected.count, "\(what): point count")
        for (j, (p, q)) in zip(got, expected).enumerated() {
            for axis in 0..<3 {
                XCTAssertEqual(p[axis], q[axis], accuracy: 1e-9, "\(what) point \(j) axis \(axis)")
            }
        }
    }

    func testAxlesAndPartsAreNumberedAsInTheMockup() {
        XCTAssertEqual(BikeModel.rearAxle, V3(0, 0.318, 0))
        XCTAssertEqual(BikeModel.frontAxle, V3(1.168, 0.308, 0))
        XCTAssertEqual(BikeModel.bottomBracket, V3(0.47, 0.315, 0))
        XCTAssertEqual(Part.allCases, [.frame, .shell, .cells, .lid, .board, .hub, .stator, .planet,
                                       .rear, .front, .fork, .bars, .seat, .swing, .crank, .lamp])
        XCTAssertEqual(Part.allCases.map(\.rawValue), Array(0..<16))
    }

    func testMatricesMultiplyLikeTheMockup() throws {
        let m = try CoreVectors.load("matrices", as: Matrices.self)
        let product = Mat4(m.a) * Mat4(m.b)
        XCTAssertEqual(MemoryLayout<Mat4>.stride, 64)
        assertSame(floats([product]), m.product, perItem: 4, "column")
        let moved = Mat4(m.a).transform(V3(m.point[0], m.point[1], m.point[2]))
        for i in 0..<4 { XCTAssertEqual(moved[i], m.moved[i], accuracy: 1e-9) }
        assertSame(floats([Mat4.identity * Mat4(m.a)]), m.a, perItem: 4, "column")
    }

    func testVectorHelpers() {
        let x = V3(1, 0, 0), y = V3(0, 1, 0)
        XCTAssertEqual(x.cross(y), V3(0, 0, 1))
        XCTAssertEqual(x.dot(y), 0)
        XCTAssertEqual(V3(3, 0, 4).normalized, V3(0.6, 0, 0.8))
        XCTAssertEqual(V3(0, 0, 0).normalized, V3(0, 0, 0))
    }

    /// The limit is for a release build; a debug build is several times slower, so there it is not held to it.
    func testBuildsQuickly() {
        var best = Double.infinity
        for _ in 0..<5 {
            let start = Date()
            let model = BikeModel()
            best = min(best, Date().timeIntervalSince(start))
            XCTAssertEqual(model.lines.count, 5344)
        }
        print(String(format: "BikeModel() took %.1f ms", best * 1000))
        #if !DEBUG
        XCTAssertLessThan(best, 0.15)
        #endif
    }
}
