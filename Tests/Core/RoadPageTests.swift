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

    // MARK: Picking a place

    func testTheButtonsForStandingLieOnTheMapAndOnNothingElse() {
        each(phones) { what, _, g in
            XCTAssertTrue(g.search.width >= 56 && g.search.height >= 56, what)
            XCTAssertFalse(g.search.overlaps(g.center), what)
            XCTAssertTrue(g.search.top >= g.map.top && g.search.left >= g.map.left, what)
            XCTAssertLessThanOrEqual(g.search.bottom, g.map.bottom - RoadGrid.legalHeight, "\(what): Apple's logo and the Legal link stay free")
            XCTAssertLessThanOrEqual(width("Search", 20 * TextFit.mostPlaced) + 16, g.search.width, what)
        }
    }

    func testTheSheetTakesThePlaceOfTheSliderAndNothingOfTheMap() {
        each(phones) { what, layout, g in
            XCTAssertFalse(g.sheet.overlaps(g.map), what)
            if let legend = g.legend { XCTAssertFalse(g.sheet.overlaps(legend), what) }
            XCTAssertFalse(g.sheet.overlaps(g.numbers), what)
            XCTAssertLessThanOrEqual(g.sheet.bottom, layout.stageTop + layout.stageHeight, what)
            let title = box(g.sheetTitle, 26 * TextFit.mostPlaced), info = box(g.sheetInfo, 18 * TextFit.mostPlaced)
            XCTAssertGreaterThanOrEqual(title.top, g.sheet.top + 4, what)
            XCTAssertLessThanOrEqual(title.bottom, info.top + 1, what)
            XCTAssertLessThanOrEqual(info.bottom, g.sheetGo.top - 2, what)
            for button in [g.sheetGo, g.sheetMaps, g.sheetClear] { XCTAssertTrue(button.height >= 44 && button.width >= 44, what) }
            XCTAssertFalse(g.sheetGo.overlaps(g.sheetMaps), what)
            XCTAssertFalse(g.sheetClear.overlaps(g.sheetMaps), what)
        }
    }

    func testTheWordsOfTheSheetFit() {
        for (name, layout) in phones {
            let g = RoadGrid(layout), k = TextFit.mostPlaced, all = layout.width - 2 * ScreenGrid.margin
            XCTAssertLessThanOrEqual(width("Try again", 22 * k, "SemiBold") + 16, g.sheetGo.width, name)
            XCTAssertLessThanOrEqual(width("Open in Apple Maps", 22 * k, "SemiBold") + 16, g.sheetMaps.width, name)
            XCTAssertLessThanOrEqual(width("Clear", 20 * k) + 8, g.sheetClear.width, name)
            for info in ["Apple knows no bike route and no car route there.", "No bike route, and every car route has a highway.",
                         "No bike route. Asking for a car route.", "No signal, so no directions.", "Apple gave no route. Try again.",
                         "Car route, no highways, 88.8 mi"] {
                XCTAssertLessThanOrEqual(width(info, 18 * k), all, "\(name): \(info)")
            }
            // Over the numbers while riding, where "Hold to leave this screen" can stand too.
            for words in [WayThere.Kind.car.words, "No route yet"] { XCTAssertLessThanOrEqual(width(words, 20 * RoadGrid.mostNote), all, name) }
        }
    }

    /// The band: an arrow, how far, and at least the beginning of a long name in letters of 26 points.
    func testTheBandHasRoomForAName() {
        for (name, layout) in phones {
            let room = layout.width - 2 * ScreenGrid.margin - 40 - 12 - width("0.8 mi", 40, "SemiBold") - 14
            for road in ["Acres Road", "The Embarcadero", "Golden Gate Ave"] {
                XCTAssertLessThanOrEqual(width(road, 26, "SemiBold"), room, "\(name): \(road)")
            }
            for words in ["Off the route", RoadWords.toRoute] { XCTAssertLessThanOrEqual(width(words, 28, "SemiBold"), room + width("0.8 mi", 40, "SemiBold"), "\(name): \(words)") }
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
            var states: [LimitKnock.Status] = [.unread, .unsupported, .assist, .assistLost, .lock(0), .sending(4, to: 0), .waiting(4, for: 0), .throttle(0, for: 4)]
            for step in 0...4 { states += [.on(step), .unconfirmed(step)] }
            for note in states.map({ AmpLimit.state($0).note }) {
                XCTAssertLessThanOrEqual(width(note, 17 * RoadGrid.mostNote), all, "\(name): \(note)")
            }
            XCTAssertLessThanOrEqual(width("Amp limit", 22, "SemiBold") + 16 + width("now charging", 20) + 6 + width("12.3 A", 34, "SemiBold"), all, name)
            XCTAssertGreaterThan(g.back.right, ScreenGrid.margin + width("Back to the bike", 20 * TextFit.mostPlaced))
            XCTAssertLessThan(width("Map", 20 * TextFit.mostPlaced, "SemiBold") + 24 + width("Satellite", 20 * TextFit.mostPlaced, "SemiBold") + ScreenGrid.margin, g.look.width, name)
            XCTAssertLessThan(width(RideWatch.holdWords, 20 * RoadGrid.mostNote), all, name)
        }
    }

    /// Beside "Back to the bike", over the wheelie screen, at the largest text that screen takes (WheelieHost).
    func testWhatArmingDoesToTheLimitFitsBesideTheWayBack() {
        for (name, wide, scale) in [("Pro", 402.0, 1.4), ("SE", 375, 1.4), ("SE zoomed", 320, 1)] {
            let both = width("Back to the bike", 20 * scale) + 16 + width(AmpLimit.armed, 15 * scale)
            XCTAssertLessThanOrEqual(both, wide - 2 * ScreenGrid.margin, name)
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
        // From the step that was asked for, not from the one in force: so the way back to that one is told as well.
        slide.down(track.x(4), isOn: true)
        XCTAssertEqual(slide.up(track, from: 2), 4)
        XCTAssertEqual(AmpLimit.state(.waiting(4, for: 2)).chosen, 2)
        // A higher one that waits can be asked for once more.
        XCTAssertNil(AmpLimit.state(.throttle(0, for: 2)).chosen)
        XCTAssertEqual(AmpLimit.state(.on(1)).chosen, 1)
        // The bike has not said that it is at Full, so Full can be asked for.
        slide.down(track.x(4), isOn: true)
        XCTAssertEqual(slide.up(track, from: AmpLimit.state(.unconfirmed(4)).chosen), 4)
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

    /// The page together with the speeds that move it, as the app joins them.
    private struct Road {
        var watch = RideWatch(), page = RoadPageRule(), now = 0.0
        var destination = false, blocked = false

        mutating func go(_ seconds: Double, mph: Double?) {
            for _ in 0..<Int(seconds * 2) {
                now += 0.5
                if let mph { watch.gps(mps: mph / 2.236936, at: now) }
                watch.update(now: now, linked: true, blocked: blocked)
                page.update(now: now, mph: watch.speed(at: now)?.mph, isRiding: watch.isRiding, isLeft: watch.isLeft,
                            hasDestination: destination, isBlocked: blocked)
            }
        }
    }

    func testOpenedByHandWithoutRidingThePhonesOwnTimerCounts() {
        var road = Road()
        road.go(4, mph: 0)
        road.page.open()
        road.go(1, mph: 0)
        XCTAssertTrue(road.page.shown.isOpen)
        XCTAssertFalse(road.page.keepsAwake)
        // A ride that was over before it was opened does not count.
        var later = Road()
        later.go(10, mph: 15)
        later.go(10, mph: 0)
        XCTAssertFalse(later.page.isOpen)
        later.page.open()
        later.go(1, mph: 0)
        XCTAssertFalse(later.page.keepsAwake)
    }

    func testAtARedLightTheScreenStaysOnForFiveMinutes() {
        for isByHand in [true, false] {
            var road = Road()
            road.destination = !isByHand
            if isByHand { road.page.open() }
            road.go(20, mph: 15)
            XCTAssertTrue(road.page.keepsAwake)
            XCTAssertEqual(road.page.shown, RoadPageRule.Shown(isOpen: true, showsBack: false, isParked: false))
            road.go(299, mph: 0)
            XCTAssertTrue(road.page.isParked)
            XCTAssertTrue(road.page.keepsAwake, "4 min 59 s after it last moved")
            road.go(5, mph: 0)
            XCTAssertTrue(road.page.isOpen)
            XCTAssertFalse(road.page.keepsAwake, "after that the phone's own timer counts")
            road.go(2, mph: 15)
            XCTAssertTrue(road.page.keepsAwake, "and from the start again with the next light")
            road.go(200, mph: 0)
            XCTAssertTrue(road.page.keepsAwake)
            road.page.leave()
            XCTAssertFalse(road.page.keepsAwake)
            road.page.open()
            road.go(1, mph: 0)
            XCTAssertFalse(road.page.keepsAwake, "opened again, standing")
        }
    }

    func testTheWheeliePageHasItsOwnRule() {
        var road = Road()
        road.destination = true
        road.go(20, mph: 15)
        road.blocked = true
        road.go(1, mph: 0)
        XCTAssertFalse(road.page.keepsAwake)
    }

    func testAClockThatGoesBackDoesNotKeepItOnForHours() {
        var road = Road()
        road.page.open()
        road.now = 5000
        road.go(20, mph: 15)
        road.go(10, mph: 0)
        road.now = 0
        road.watch = RideWatch()
        road.go(310, mph: 0)
        XCTAssertFalse(road.page.keepsAwake)
    }

    func testByItselfThePageKeepsAwakeExactlyAsLongAsItShows() {
        var road = Road()
        for mph in [15.0, 15, 0, 0, 0, 0, 0, 0, 0, 15, 0] {
            road.go(0.5, mph: mph)
            XCTAssertEqual(road.page.keepsAwake, road.watch.isRiding)
        }
    }
}
