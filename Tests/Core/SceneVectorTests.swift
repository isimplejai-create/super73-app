import Foundation
import XCTest

/// The scene against the mockup's own page, run frame by frame in node (reference/gen_blade_vectors.mjs).
final class SceneVectorTests: XCTestCase {
    private struct Scene: Decodable {
        struct Action: Decodable {
            let at: Int
            let `do`: String
            let place: String?
            let on: Bool?
            let value: Double?
            let id: Int?
            let x, y: Double?
        }
        struct View: Decodable {
            let x, y, z, yaw, pit, span, roll, fov, sx, sy: Double
        }
        struct Shot: Decodable {
            let frame, lineCount, overStart: Int
            let viewProjection, parts, dim: String
            let eye: [Double]
            let cut, scan: Double
            let points: [[Double]]
            let lines: String?
        }
        struct Run: Decodable {
            let name: String
            let width, height, fps: Double
            let frames: Int
            let script: [Action]
            let views: [String: View]
            let shots: [Shot]
        }
        let watts: [Double]
        let runs: [Run]
    }

    private static let scene = Result { try CoreVectors.load("scene", as: Scene.self) }

    private func floats(_ base64: String) throws -> [Float] {
        let data = try XCTUnwrap(Data(base64Encoded: base64))
        var out = [Float](repeating: 0, count: data.count / 4)
        _ = out.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        return out
    }

    private func floats<T>(_ values: [T]) -> [Float] {
        values.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// Reports only the first wrong float.
    private func assertSame(_ got: [Float], _ expected: [Float], _ accuracy: Float, perItem: Int, _ what: String) {
        XCTAssertEqual(got.count, expected.count, "\(what): float count")
        if let i = zip(got, expected).enumerated().first(where: { !(abs($0.element.0 - $0.element.1) <= accuracy) })?.offset {
            XCTFail("\(what) \(i / perItem), float \(i % perItem): \(got[i]), mockup has \(expected[i])")
        }
    }

    /// The mockup's clip space has z from -w to w, Metal's from 0 to w.
    private func asWebGL(_ m: Mat4) -> [Float] {
        floats([m.c0, m.c1, m.c2, m.c3].map { SIMD4<Float>($0.x, $0.y, 2 * $0.z - $0.w, $0.w) })
    }

    private func play(_ run: Scene.Run, _ watts: [Double]) throws {
        let engine = SceneEngine()
        engine.layout = BladeLayout(width: run.width, height: run.height, top: 0, bottom: 0)
        var inputs = SceneInputs(watts: 0, level: 2, previewLevel: nil, tiltX: 0, tiltY: 0, reduceMotion: false)
        for frame in 1...run.frames {
            for action in run.script where action.at == frame {
                switch action.do {
                case "go": engine.go(try XCTUnwrap(Place(rawValue: action.place ?? "")))
                case "apart": engine.setApart(action.on ?? false)
                case "open": engine.open()
                case "slide": inputs.previewLevel = action.value
                case "level":
                    inputs.previewLevel = nil
                    inputs.level = Int(action.value ?? 0)
                case "tiltX": inputs.tiltX = action.value ?? 0
                case "tiltY": inputs.tiltY = action.value ?? 0
                default:
                    let phase = try XCTUnwrap(["began": .began, "moved": .moved, "ended": .ended][action.do] as SceneTouch.Phase?)
                    let id = action.id ?? 0
                    // The mockup lifts a finger where it last was.
                    let at = phase == .ended ? lastTouch[id] ?? (0, 0) : (action.x ?? 0, action.y ?? 0)
                    lastTouch[id] = at
                    _ = engine.touch(SceneTouch(phase: phase, id: id, x: at.0, y: at.1))
                }
            }
            if frame <= watts.count { inputs.watts = watts[frame - 1] }
            engine.step(1 / run.fps, inputs)
            guard let shot = run.shots.first(where: { $0.frame == frame }) else { continue }
            let what = "\(run.name), frame \(frame):"
            assertSame(asWebGL(engine.viewProjection), try floats(shot.viewProjection), 1e-4, perItem: 4, "\(what) camera column")
            assertSame(floats(engine.partMatrices), try floats(shot.parts), 1e-4, perItem: 16, "\(what) part")
            assertSame(engine.dim, try floats(shot.dim), 1e-4, perItem: 1, "\(what) dim")
            for axis in 0..<3 { XCTAssertEqual(engine.eye[axis], shot.eye[axis], accuracy: 1e-4, "\(what) eye") }
            XCTAssertTrue(engine.cut.on, what)
            XCTAssertEqual(engine.cut.x, shot.cut, accuracy: 1e-4, "\(what) cut")
            XCTAssertEqual(engine.cut.z, 0.0005, what)
            XCTAssertEqual(Double(engine.scan.y), shot.scan, accuracy: 1e-4, "\(what) scan")
            XCTAssertEqual([engine.scan.x, engine.scan.z, engine.scan.w], [0, 1, 55], what)
            XCTAssertEqual(engine.dynamicLines.count, shot.lineCount, "\(what) lines")
            XCTAssertEqual(engine.overStart, shot.overStart, "\(what) first line on top")
            for (p, want) in zip([V3(0, 0.318, 0), V3(1.168, 0.308, 0.1), V3(0.67, 0.79, -0.2)], shot.points) {
                let q = engine.project(p)
                XCTAssertEqual(q.x, want[0], accuracy: 0.05, "\(what) screen x")
                XCTAssertEqual(q.y, want[1], accuracy: 0.05, "\(what) screen y")
                XCTAssertEqual(q.w, want[2], accuracy: 1e-3, "\(what) distance")
            }
            if let lines = shot.lines {
                assertSame(floats(engine.dynamicLines), try floats(lines), 1e-3, perItem: 16, "\(what) line")
            }
        }
    }

    private var lastTouch: [Int: (Double, Double)] = [:]

    func testMovesLikeTheMockupInEveryRun() throws {
        let scene = try Self.scene.get()
        XCTAssertEqual(scene.watts.count, 180)
        XCTAssertEqual(scene.runs.count, 18)
        for run in scene.runs {
            lastTouch = [:]
            try play(run, scene.watts)
        }
    }

    func testCameraPlacesAreTheMockupsOnBothStages() throws {
        for run in try Self.scene.get().runs {
            let layout = BladeLayout(width: run.width, height: run.height, top: 0, bottom: 0)
            XCTAssertEqual(run.views.count, 12)
            for (name, v) in run.views {
                let apart = name.hasSuffix("Apart")
                let place = try XCTUnwrap(Place(rawValue: apart ? String(name.dropLast(5)) : name))
                let got = layout.view(place, apart: apart)
                let numbers = [got.x, got.y, got.z, got.yaw, got.pitch, got.span, got.roll, got.fov, got.sx, got.sy]
                for (a, b) in zip(numbers, [v.x, v.y, v.z, v.yaw, v.pit, v.span, v.roll, v.fov, v.sx, v.sy]) {
                    XCTAssertEqual(a, b, accuracy: 1e-9, name)
                }
            }
        }
    }
}
