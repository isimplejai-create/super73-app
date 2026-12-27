import XCTest

/// Rides and Controller: nothing overlaps, from the numbers they are drawn from.
final class FactGridTests: XCTestCase {
    private let phones: [(String, BladeLayout)] = [
        ("SE", BladeLayout(width: 375, height: 667, top: 20, bottom: 0)),
        ("mini", BladeLayout(width: 375, height: 812, top: 50, bottom: 34)),
        ("16 Pro", BladeLayout(width: 402, height: 874, top: 62, bottom: 34)),
        ("Pro Max", BladeLayout(width: 440, height: 956, top: 62, bottom: 34)),
    ]

    /// At the largest text size that still has its place around the bike.
    private func box(_ baseline: Double, _ size: Double) -> (top: Double, bottom: Double) {
        (baseline - 0.69 * size * TextFit.mostPlaced, baseline + 0.2 * size * TextFit.mostPlaced)
    }

    func testTopToBottom() {
        for (name, layout) in phones {
            let g = FactGrid(layout)
            var boxes = [box(g.caption, 20), (g.big - 0.688 * g.bigSize, g.big)]
            boxes += (0..<3).map { box(g.row($0), 20) } + [box(g.note, 15), box(g.last, 20), box(g.actions, 20)]
            for (a, b) in zip(boxes, boxes.dropFirst()) { XCTAssertLessThanOrEqual(a.1, b.0 + 1.5, "\(name): \(a) \(b)") }
            // What the level control says begins there.
            XCTAssertLessThanOrEqual(boxes.last!.1 + 5, layout.levelY - 38 - 0.69 * 17 * TextFit.mostPlaced, name)
            // The drawing keeps the upper part of the stage.
            XCTAssertGreaterThan(g.caption, layout.stageTop + 0.39 * layout.stageHeight, name)
        }
    }

    func testWordsInPlaceOfANumber() {
        for (name, layout) in phones {
            let g = FactGrid(layout)
            XCTAssertGreaterThan(g.phraseCaption, g.caption, "\(name): the caption comes down to lower words")
            XCTAssertLessThanOrEqual(box(g.phraseCaption, 20).bottom, g.big - 0.8 * ScreenGrid.phrase, name)
        }
    }

    /// The tyre comes down to the caption on the small phone. By then it has sunk into the dark.
    func testTheDarkIsWholeWhereTheCaptionBegins() {
        for (name, layout) in phones {
            let g = FactGrid(layout), end = layout.levelY - 38
            for caption in [g.caption, g.phraseCaption] {
                let from = g.sinking(to: caption)
                XCTAssertLessThanOrEqual(from + FactGrid.sinks * (end - from), box(caption, 20).top, name)
                // The hub is what the camera looks at.
                XCTAssertGreaterThan(from, layout.stageTop + 0.26 * layout.stageHeight, name)
            }
        }
    }

    func testEachActionHasRoomForAFinger() {
        for (name, layout) in phones {
            let g = FactGrid(layout)
            // Touch areas are 44 high around the middle of the words.
            XCTAssertGreaterThanOrEqual(g.actions - g.last, 38, name)
        }
    }
}
