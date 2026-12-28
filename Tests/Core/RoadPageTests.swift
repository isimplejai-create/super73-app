import XCTest

/// The riding page: where everything stands, what a finger does, and what stays readable. The numbers are the ones the
/// page is drawn from.
final class RoadPageTests: XCTestCase {
    private let phones: [(String, BladeLayout)] = [
        ("SE", BladeLayout(width: 375, height: 667, top: 20, bottom: 0)),
        ("mini", BladeLayout(width: 375, height: 812, top: 50, bottom: 34)),
        ("16 Pro", BladeLayout(width: 402, height: 874, top: 62, bottom: 34)),
        ("Pro Max", BladeLayout(width: 440, height: 956, top: 62, bottom: 34)),
    ]
    private let zoomed = ("SE zoomed", BladeLayout(width: 320, height: 568, top: 20, bottom: 0))

    private func width(_ text: String, _ size: Double, _ weight: String = "Medium") -> Double { FontWidths.width(text, size, weight) }

    private func each(_ phones: [(String, BladeLayout)], _ check: (String, BladeLayout, RoadGrid) -> Void) {
        for (name, layout) in phones {
            for hasTurn in [false, true] {
                for hasLegend in [false, true] {
                    check("\(name), turn \(hasTurn), legend \(hasLegend)", layout,
                          RoadGrid(layout, hasTurn: hasTurn, hasLegend: hasLegend))
                }
            }
        }
    }

    // MARK: Sizes

    func testSpeedIsTheBiggestThing() {
        for (name, least) in [("16 Pro", 190.0), ("SE", 160), ("mini", 160), ("Pro Max", 190)] {
            let layout = phones.first { $0.0 == name }!.1
            let g = RoadGrid(layout)
            XCTAssertGreaterThanOrEqual(2 * TextFit.digit * g.speedSize(slots: 2), least, name)
            XCTAssertGreaterThanOrEqual(g.speedSize(slots: 2), 3.5 * g.valueSize, name)
            // Level, battery and amps, as high as they print on glass: 1 point is 0.156 mm on the SE and 0.166 on the 16 Pro.
            XCTAssertGreaterThanOrEqual(TextFit.cap * g.valueSize * 0.156, 5, "\(name): readable at arm's length")
        }
    }

    func testThreeDigitsKeepTheirPlace() {
        each(phones + [zoomed]) { what, _, g in
            XCTAssertLessThanOrEqual(3 * TextFit.digit * g.speedSize(slots: 3), g.column - ScreenGrid.margin - RoadGrid.gap + 0.01, what)
        }
    }

    func testTheSliderIsLargeEnoughForAGlove() {
        each(phones + [zoomed]) { what, layout, g in
            XCTAssertGreaterThanOrEqual(g.limit.height, 76, what)
            XCTAssertGreaterThanOrEqual(LimitTrack.thumb, 64, what)
            XCTAssertLessThanOrEqual(g.limit.bottom, layout.stageTop + layout.stageHeight, what)
        }
    }

    func testTheMapKeepsAUsefulPart() {
        each(phones) { what, layout, g in
            XCTAssertGreaterThanOrEqual(g.map.height, layout.isTall ? 240 : 170, what)
            XCTAssertEqual(g.map.width, layout.width, what)
        }
        each([zoomed]) { what, _, g in XCTAssertGreaterThanOrEqual(g.map.height, 80, what) }
    }

    // MARK: Nothing on anything

    func testAreasDoNotOverlap() {
        each(phones + [zoomed]) { what, layout, g in
            let areas = [("back", g.back), ("look", g.look), ("numbers", g.numbers), ("turn", g.turn), ("map", g.map),
                         ("legend", g.legend), ("limit words", g.limitWords), ("limit", g.limit)].compactMap { a in a.1.map { (a.0, $0) } }
            for (i, a) in areas.enumerated() {
                XCTAssertTrue(a.1.left >= 0 && a.1.right <= layout.width && a.1.width > 0 && a.1.height > 0, "\(what): \(a.0)")
                for b in areas[(i + 1)...] { XCTAssertFalse(a.1.overlaps(b.1), "\(what): \(a.0) and \(b.0)") }
            }
            for a in [g.back, g.look] { XCTAssertTrue(a.height >= 44 && a.width >= 44, what) }
        }
    }

    func testAPointHasOneOwner() {
        each(phones + [zoomed]) { what, layout, g in
            for x in stride(from: 1, to: layout.width, by: 7) {
                for y in stride(from: 0, to: layout.height, by: 3) {
                    let owners = [g.numbers, g.map, g.limit].filter { $0.contains(x, y) }.count
                    XCTAssertLessThanOrEqual(owners, 1, "\(what) at \(x), \(y)")
                }
            }
        }
    }

    func testTheCenterButtonLeavesTheLogoAndTheLegalLinkFree() {
        each(phones) { what, _, g in
            XCTAssertTrue(g.center.width >= 56 && g.center.height >= 56, what)
            XCTAssertTrue(g.center.top >= g.map.top && g.center.right <= g.map.right, what)
            XCTAssertLessThanOrEqual(g.center.bottom, g.map.bottom - RoadGrid.legalHeight, what)
        }
    }

    /// Top and bottom of text on a baseline.
    private func box(_ baseline: Double, _ size: Double) -> (top: Double, bottom: Double) { (baseline - 0.69 * size, baseline + 0.2 * size) }

    func testNumbersTopToBottom() {
        for (name, layout) in phones + [zoomed] {
            let g = RoadGrid(layout), size = g.speedSize(slots: 2)
            let left = [(g.speed - TextFit.cap * size, g.speed), box(g.unit, Blade0.unit)]
            var right: [(top: Double, bottom: Double)] = []
            for i in 0..<3 {
                right += [box(g.caption(i), 17 * TextFit.mostPlaced), (g.value(i) - TextFit.cap * g.valueSize, g.value(i))]
            }
            for boxes in [left, right] {
                for (a, b) in zip(boxes, boxes.dropFirst()) { XCTAssertLessThanOrEqual(a.1, b.0 + 0.5, "\(name): \(a) \(b)") }
                XCTAssertGreaterThanOrEqual(boxes[0].0, g.numbers.top, name)
                XCTAssertLessThanOrEqual(boxes.last!.1, g.numbers.bottom - 4, "\(name): clear of the line under it")
            }
            let low = [(g.limitWords.top, g.limitWords.top), box(g.limitTitle, 34), box(g.limitNote, 17 * RoadGrid.mostNote), (g.limit.top, g.limit.bottom)]
            for (a, b) in zip(low, low.dropFirst()) { XCTAssertLessThanOrEqual(a.0, b.0, name) }
            XCTAssertLessThanOrEqual(box(g.limitTitle, 22).bottom + 2, box(g.limitNote, 17 * RoadGrid.mostNote).top, name)
            XCTAssertLessThanOrEqual(box(g.limitNote, 17 * RoadGrid.mostNote).bottom, g.limit.top + 1, name)
        }
    }

    private enum Blade0 { static let unit = 30.0 }

    // MARK: Words

    func testNumbersFitTheirColumn() {
        for (name, layout) in phones + [zoomed] {
            let g = RoadGrid(layout)
            for text in ["+4", "100%", "--", "25.7 A", "50.2 A", "under 0.3 A", "charging 12.3 A"] {
                let part = NumberWords(text)
                let before = part.before.map { width($0, RoadGrid.beforeSize, "SemiBold") + RoadGrid.beforeGap } ?? 0
                let size = g.valueSize(number: width(part.number, 1, "SemiBold"), before: before)
                XCTAssertLessThanOrEqual(before + width(part.number, size, "SemiBold"), g.room + 0.01, "\(name): \(text)")
                if part.before == nil { XCTAssertEqual(size, g.valueSize, "\(name): \(text) is as large as the others") }
                XCTAssertGreaterThanOrEqual(size, name == "SE zoomed" ? 19 : 28, "\(name): \(text)")
            }
            guard name != "SE zoomed" else { continue }
            for text in ["Level", "Level, no reading", "Battery, unverified", "Battery, no reading", "Battery amps", "Amps, no reading"] {
                XCTAssertLessThanOrEqual(width(text, 17 * TextFit.mostPlaced), g.room, "\(name): \(text)")
            }
            // Under the speed: where it is from.
            XCTAssertLessThanOrEqual(width("km/h", 30) + 8 + width("display, unverified", 18), g.column - ScreenGrid.margin - 6, name)
        }
    }

    func testWordsAroundTheSliderFit() {
        for (name, layout) in phones {
            let g = RoadGrid(layout), all = layout.width - 2 * ScreenGrid.margin
            for note in [AmpLimit.needsFirmware, AmpLimit.assistRuns] {
                XCTAssertLessThanOrEqual(width(note, 17 * RoadGrid.mostNote), all, "\(name): \(note)")
            }
            XCTAssertLessThanOrEqual(width("Amp limit", 22, "SemiBold") + 16 + width("now charging", 20) + 6 + width("12.3 A", 34, "SemiBold"), all, name)
            XCTAssertGreaterThan(g.back.right, ScreenGrid.margin + width("Back to the bike", 20 * TextFit.mostPlaced))
            XCTAssertLessThan(width("Map", 20 * TextFit.mostPlaced, "SemiBold") + 24 + width("Satellite", 20 * TextFit.mostPlaced, "SemiBold") + ScreenGrid.margin, g.look.width, name)
            XCTAssertLessThan(width(RideWatch.holdWords, 20 * RoadGrid.mostNote), all, name)
        }
    }

    func testANumberAndTheWordBeforeIt() {
        XCTAssertEqual(NumberWords("25.7 A"), NumberWords(before: nil, number: "25.7 A"))
        XCTAssertEqual(NumberWords("under 0.3 A"), NumberWords(before: "under", number: "0.3 A"))
        XCTAssertEqual(NumberWords("charging 2.1 A"), NumberWords(before: "charging", number: "2.1 A"))
        XCTAssertEqual(NumberWords("+4"), NumberWords(before: nil, number: "+4"))
    }

    // MARK: Touches

    func testTheHoldCountsOnTheNumbersOnly() {
        var t = RoadTouches()
        XCTAssertFalse(t.isHold)
        t.set(.map, isDown: true)
        XCTAssertFalse(t.isHold)
        t.set(.map, isDown: false)
        t.set(.limit, isDown: true)
        XCTAssertFalse(t.isHold)
        t.set(.limit, isDown: false)
        t.set(.numbers, isDown: true)
        XCTAssertTrue(t.isHold)
        t.set(.numbers, isDown: false)
        XCTAssertFalse(t.isHold)
    }

    func testAHandOnTheNumbersWhileAnotherFingerWorksIsNoHold() {
        for other in [RoadTouches.Zone.map, .limit] {
            var t = RoadTouches()
            t.set(.numbers, isDown: true)
            t.set(other, isDown: true)
            XCTAssertFalse(t.isHold)
            t.set(other, isDown: false)
            XCTAssertFalse(t.isHold, "it does not start to count again by itself")
            t.set(.numbers, isDown: false)
            t.set(.numbers, isDown: true)
            XCTAssertTrue(t.isHold)
            t.set(.numbers, isDown: false)
            // The other finger was first.
            t.set(other, isDown: true)
            t.set(.numbers, isDown: true)
            XCTAssertFalse(t.isHold)
            t.set(other, isDown: false)
            XCTAssertFalse(t.isHold)
        }
    }

    // MARK: The slider

    private let track = LimitTrack(width: 402)

    func testStepsAreEvenAndTheThumbCoversNoNeighbour() {
        for (_, layout) in phones {
            let track = LimitTrack(width: layout.width)
            let xs = AmpLimit.steps.indices.map(track.x)
            for (a, b) in zip(xs, xs.dropFirst()) {
                XCTAssertEqual(b - a, xs[1] - xs[0], accuracy: 1e-9)
                XCTAssertGreaterThanOrEqual(b - a, LimitTrack.thumb / 2 + width("30", 34, "SemiBold") / 2)
            }
            XCTAssertEqual(xs[0] - LimitTrack.thumb / 2, ScreenGrid.margin, accuracy: 1e-9)
            XCTAssertEqual(xs[4] + LimitTrack.thumb / 2, layout.width - ScreenGrid.margin, accuracy: 1e-9)
            for i in xs.indices { XCTAssertEqual(track.step(at: xs[i] + 5), i) }
            XCTAssertEqual(track.step(at: -50), 0)
            XCTAssertEqual(track.step(at: 5000), 4)
        }
    }

    func testAValueIsSetOnceWhenTheFingerLifts() {
        var slide = LimitSlide(), told: [Int] = []
        slide.down(track.x(4), isOn: true)
        for i in [3, 2, 1, 2] { slide.moved(track.x(i)) }
        XCTAssertEqual(slide.finger, track.x(2))
        if let i = slide.up(track, from: 4) { told.append(i) }
        XCTAssertNil(slide.finger)
        if let i = slide.up(track, from: 4) { told.append(i) }
        XCTAssertEqual(told, [2])
        slide.down(track.x(2), isOn: true)
        XCTAssertNil(slide.up(track, from: 2), "nothing new")
    }

    func testAFingerThatIsTakenAwaySetsNothing() {
        var slide = LimitSlide()
        slide.down(track.x(0), isOn: true)
        slide.taken()
        XCTAssertNil(slide.finger)
        XCTAssertNil(slide.up(track, from: 4))
    }

    func testGreyDoesNotMove() {
        var slide = LimitSlide()
        slide.down(track.x(0), isOn: false)
        slide.moved(track.x(1))
        XCTAssertNil(slide.finger)
        XCTAssertNil(slide.up(track, from: 4))
        // It became grey under the finger: the assist started.
        slide.down(track.x(0), isOn: true)
        slide.follow(isOn: false)
        slide.moved(track.x(1))
        XCTAssertNil(slide.up(track, from: 4))
    }

    // MARK: The word on the ruler

    func testMapStandsAheadOfTheBike() {
        for (name, layout) in phones + [zoomed] {
            let band = layout.mapBand, top = ScreenGrid(layout, asksForLink: false).topLine
            XCTAssertGreaterThan(layout.mapStation, layout.rulerY(1.476), "\(name): on the ruler")
            XCTAssertLessThan(layout.mapStation, layout.rulerY(1.168 + 0.17), "\(name): ahead of the front wheel")
            XCTAssertGreaterThanOrEqual(band.bottom - band.top, name == "SE zoomed" ? 41 : 43.9, name)
            XCTAssertLessThanOrEqual(band.bottom, layout.touchBand(.rides).top + 1e-9, name)
            XCTAssertGreaterThanOrEqual(band.top, top + 15, "\(name): below Take apart")
            XCTAssertLessThanOrEqual(layout.rulerX + 25 + width("Map", 18, "SemiBold"), layout.width - 4, name)
        }
    }

    // MARK: The phone's screen

    func testThePageKeepsThePhoneAwakeOnlyWhileMoving() {
        var watch = RideWatch(), page = RoadPageRule(), now = 0.0
        func go(_ seconds: Double, mph: Double?) {
            for _ in 0..<Int(seconds * 2) {
                now += 0.5
                if let mph { watch.gps(mps: mph / 2.236936, at: now) }
                watch.update(now: now, linked: true, blocked: false)
                page.update(now: now, mph: watch.speed(at: now)?.mph, isRiding: watch.isRiding, isLeft: watch.isLeft,
                            hasDestination: false, isBlocked: false)
            }
        }
        go(4, mph: 0)
        page.open()
        go(1, mph: 0)
        XCTAssertTrue(page.shown.isOpen)
        XCTAssertFalse(page.keepsAwake, "opened standing: the phone's own timer counts")
        go(1, mph: 15)
        XCTAssertTrue(page.keepsAwake)
        XCTAssertEqual(page.shown, RoadPageRule.Shown(isOpen: true, showsBack: false, isParked: false))
        go(5, mph: 0)
        XCTAssertFalse(page.keepsAwake)
        page.leave()
        XCTAssertEqual(page.shown, RoadPageRule.Shown())
        // By itself: exactly as long as the riding screen did.
        for mph in [15.0, 15, 0, 0, 0, 0, 0, 0, 0, 15, 0] {
            go(0.5, mph: mph)
            XCTAssertEqual(page.keepsAwake, watch.isRiding)
        }
    }
}
