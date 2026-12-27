import XCTest

/// Nothing overlaps: checked with the numbers the screens are drawn from, on every size of iPhone that runs iOS 18.
final class ScreenGridTests: XCTestCase {
    private let phones: [(String, BladeLayout)] = [
        ("SE", BladeLayout(width: 375, height: 667, top: 20, bottom: 0)),
        ("mini", BladeLayout(width: 375, height: 812, top: 50, bottom: 34)),
        ("16 Pro", BladeLayout(width: 402, height: 874, top: 62, bottom: 34)),
        ("Pro Max", BladeLayout(width: 440, height: 956, top: 62, bottom: 34)),
    ]

    /// Top and bottom of text on a baseline: figures and capitals are 0.69 high, tails 0.2 deep. At the largest text size
    /// that still has its place around the bike.
    private func box(_ baseline: Double, _ size: Double) -> (top: Double, bottom: Double) {
        (baseline - 0.69 * size * TextFit.mostPlaced, baseline + 0.2 * size * TextFit.mostPlaced)
    }

    func testBikePlaceTopToBottom() {
        for (name, layout) in phones {
            for asks in [false, true] {
                let g = ScreenGrid(layout, asksForLink: asks, scale: TextFit.mostPlaced)
                var boxes = [box(g.topLine, 20)]
                if asks { boxes += [box(g.advice, 17), box(g.actions, 20)] }
                boxes += [box(g.speedCaption, 17), (g.speed - 0.688 * g.speedSize, g.speed)]
                if !asks { boxes += [box(g.display, 17), box(g.displayNote, 15)] }
                boxes += [box(g.amps - g.cellStep, 17), box(g.amps, 25)]
                if let seat = g.seatLine { boxes += [(seat, seat), box(seat + 17, 15)] }
                // The level control's own words come last, and are there while everything above is.
                boxes += [(g.rowRule, g.rowRule), box(g.rowCaption, 16), box(g.row, 25), box(g.levelLine, 17)]
                for (a, b) in zip(boxes, boxes.dropFirst()) {
                    XCTAssertLessThanOrEqual(a.bottom, b.top + 1.5, "\(name), asks \(asks): \(a) \(b)")
                }
                XCTAssertGreaterThanOrEqual(boxes[0].top, layout.stageTop)
                XCTAssertLessThanOrEqual(boxes.last!.bottom, layout.levelY - 31, "\(name): the jaws begin there")
            }
        }
    }

    func testSpeedStaysOffTheDrawing() {
        for (name, layout) in phones {
            let g = ScreenGrid(layout, asksForLink: false)
            let fender = layout.rulerX - 0.645 * layout.scale
            XCTAssertLessThanOrEqual(ScreenGrid.margin + 2 * TextFit.digit * g.speedSize, fender, name)
            XCTAssertGreaterThan(g.speedSize, 100, "\(name): it is the biggest thing here")
            XCTAssertLessThanOrEqual(g.display + 4, layout.rulerY(1.065), "\(name): the headlight begins there")
            XCTAssertGreaterThan(ScreenGrid(layout, asksForLink: true).speedSize, 60, name)
        }
    }

    func testPowerPlaceTopToBottom() {
        for (name, layout) in phones {
            let g = ScreenGrid(layout, asksForLink: false)
            let boxes = [box(g.powerCaption, 20), (g.power - 0.688 * g.powerSize, g.power), (g.chart.y0, g.chart.y1),
                         box(g.chart.y1 + 19, 16), box(g.energy, 20), box(g.range, 20), box(g.estimateNote, 15)]
            for (a, b) in zip(boxes, boxes.dropFirst()) { XCTAssertLessThanOrEqual(a.1, b.0 + 1.5, "\(name): \(a) \(b)") }
            XCTAssertLessThanOrEqual(boxes.last!.1, layout.levelY - 40, name)
            XCTAssertGreaterThan(g.chart.y1 - g.chart.y0, 90, name)
            XCTAssertLessThan(g.chart.x1, layout.rulerX)
        }
    }

    func testBatteryPlaceTopToBottom() {
        for (name, layout) in phones {
            let g = ScreenGrid(layout, asksForLink: false)
            var boxes = [box(g.batteryCaption, 20), (g.battery - 0.688 * g.batterySize, g.battery), box(g.batteryNote, 15)]
            boxes += (0..<4).map { box(g.entry($0), 20) } + [box(g.entryNote, 15)]
            for (a, b) in zip(boxes, boxes.dropFirst()) { XCTAssertLessThanOrEqual(a.1, b.0 + 1.5, "\(name): \(a) \(b)") }
            XCTAssertLessThanOrEqual(boxes.last!.1, layout.levelY - 40, name)
        }
    }

    func testRidingScreenIsAsLargeAsFits() {
        for (name, layout) in phones {
            for slots in [2.0, 3] {
                let g = RidingGrid(layout, slots: slots)
                XCTAssertLessThanOrEqual(slots * TextFit.digit * g.speedSize, layout.width - 2 * RidingGrid.margin + 0.01, name)
                let boxes = [(g.speed - 0.688 * g.speedSize, g.speed), box(g.unit, 28), (g.pair - 0.688 * g.pairSize, g.pair),
                             box(g.pairCaption, 20), box(g.amps, 34)]
                for (a, b) in zip(boxes, boxes.dropFirst()) { XCTAssertLessThanOrEqual(a.1, b.0 + 1, "\(name): \(a) \(b)") }
                XCTAssertGreaterThanOrEqual(boxes[0].0, layout.stageTop)
                XCTAssertLessThanOrEqual(boxes.last!.1, layout.stageTop + layout.stageHeight, name)
            }
            XCTAssertGreaterThan(RidingGrid(layout, slots: 2).speedSize, 380, name)
        }
    }

    /// Room for the wheelie screen's bar after a fault, and what it needs at the size it gets (WheelieHost).
    func testStopIsWholeAtTheLargestTextOfTheWheelieScreen() {
        // 568 is the small phone with its display zoomed: 320 points wide, so the words need more lines there.
        for (height, safe, largest, needs) in [(568.0, 20.0, TextFit.WheelieText.usual, 400.0), (667, 20, .xxxLarge, 459),
                                               (812, 84, .accessibility1, 577), (874, 96, .accessibility1, 577), (956, 96, .accessibility1, 577)] {
            XCTAssertEqual(TextFit.wheelieText(height: height), largest, "\(height)")
            XCTAssertLessThanOrEqual(needs, height - safe - 44 - 44, "\(height)")
        }
        XCTAssertEqual(TextFit.wheelieText(height: 0), .usual)
        XCTAssertEqual(TextFit.wheelieText(height: 599), .usual)
        XCTAssertEqual(TextFit.wheelieText(height: 600), .xxxLarge)
    }
}
