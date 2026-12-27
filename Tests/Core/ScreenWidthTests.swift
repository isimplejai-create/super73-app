import XCTest

/// Nothing runs into its neighbour: the real words, as wide as the font makes them, at the usual size and at the largest
/// one that is still placed around the bike.
final class ScreenWidthTests: XCTestCase {
    private let phones: [(String, BladeLayout)] = [
        ("SE", BladeLayout(width: 375, height: 667, top: 20, bottom: 0)),
        ("mini", BladeLayout(width: 375, height: 812, top: 50, bottom: 34)),
        ("16 Pro", BladeLayout(width: 402, height: 874, top: 62, bottom: 34)),
        ("Pro Max", BladeLayout(width: 440, height: 956, top: 62, bottom: 34)),
    ]
    private let scales = [1.0, TextFit.mostPlaced]
    private let margin = ScreenGrid.margin

    private func each(_ check: (String, BladeLayout, Double) -> Void) {
        for (name, layout) in phones { for scale in scales { check("\(name) at \(scale)", layout, scale) } }
    }

    private func width(_ text: String, _ size: Double, _ weight: String = "Regular") -> Double {
        FontWidths.width(text, size, weight)
    }

    // MARK: The top line

    /// Every state BikeLink can report, in its own words.
    private let labels = ["Starting Bluetooth", "Bluetooth is off or restarting", "Bluetooth permission needed",
                          "Bluetooth LE not available", "Not connected", "Searching", "Connecting", "Reading services",
                          "Signing in", "Connected", "Sign-in refused (wrong key?)", "Connection failed"]
    private let failures = [
        "Display not found. Search again.", "This device is not a supported display", "Could not read the sign-in challenge",
        "Sign-in not confirmed: no answer in 3 s", "Could not connect", "No bike services found",
        "Service discovery failed: The connection has timed out unexpectedly.",
        "Service discovery failed: The operation couldn’t be completed. (CBErrorDomain error 14.) The specified device has "
            + "disconnected from us and did not answer again.",
    ]

    func testTheConnectionStaysOffTakeApart() {
        each { what, layout, scale in
            for apart in ["Take apart", "Put together"] {
                let end = layout.width - margin - width(apart, 20 * scale, "Medium")
                for label in labels {
                    for aside in [nil, "RX display", "SUPER73 RX display", "MMMMMMMMMMMMMMMMM", "No drive? It starts locked.",
                                  "Controls are off."] {
                        let line = LinkWords(room: LinkWords.room(layout, apart: width(apart, 20 * scale, "Medium")), scale: scale,
                                             label: width(label, 20 * scale, "Medium"),
                                             aside: aside.map { width($0, 17 * scale) })
                        XCTAssertLessThanOrEqual(margin + line.width, end - 10, "\(what): \(label), \(aside ?? "")")
                    }
                    // The state itself is never cut.
                    XCTAssertTrue(LinkWords(room: LinkWords.room(layout, apart: width(apart, 20 * scale, "Medium")), scale: scale,
                                            label: width(label, 20 * scale, "Medium"), aside: nil).fits, "\(what): \(label)")
                }
            }
        }
    }

    func testTheNameGoesFirst() {
        let line = LinkWords(room: 200, scale: 1, label: 150, aside: 60)
        XCTAssertFalse(line.showsAside)
        XCTAssertTrue(line.fits)
        XCTAssertTrue(LinkWords(room: 240, scale: 1, label: 150, aside: 60).showsAside)
    }

    func testEveryReasonIsReadInFull() {
        each { what, layout, scale in
            for reason in failures {
                let text = reason + ". " + "Switch the bike on, close the SUPER73 app, reconnect."
                let words = text.split(separator: " ").map { width(String($0), 17 * scale) }
                let lines = LineBreaks.lines(words, space: 0.16 * 17 * scale, width: layout.width - 2 * margin)
                XCTAssertEqual(lines.flatMap { $0 }.map(\.index), Array(words.indices), "no word is lost")
                for line in lines { XCTAssertLessThanOrEqual(line.last!.x + line.last!.width, layout.width - 2 * margin, what) }
                let g = ScreenGrid(layout, asksForLink: true, adviceLines: lines.count, scale: scale)
                let bottom = g.advice + Double(lines.count - 1) * LineBreaks.step * 17 * scale + 4
                XCTAssertLessThanOrEqual(bottom, g.actions - 14 * scale, "\(what), \(lines.count) lines: \(reason)")
                // With the buttons under it, it is all above the bike's own readings.
                XCTAssertLessThan(g.actions + 10, g.amps - g.cellStep - 12, what)
                if g.showsSpeed {
                    XCTAssertLessThanOrEqual(g.actions + 9, g.speedCaption - 12 * scale, what)
                    XCTAssertGreaterThanOrEqual(g.speedSize, ScreenGrid.leastSpeed)
                }
            }
        }
    }

    // MARK: Buttons of the connection

    func testLinkButtonsStayLeftOfTheRuler() {
        each { what, layout, scale in
            for actions in [["Lock or unlock", "Change display", "Disconnect"], ["Reconnect", "Change display"],
                            ["Reconnect", "Sign-in key", "Change display"],
                            ["Choose display"], ["Open Settings"]] {
                let rows = LineBreaks.lines(actions.map { width($0, 20 * scale, "Medium") }, space: 20,
                                            width: ScreenGrid.actionRoom(layout))
                for row in rows {
                    XCTAssertLessThanOrEqual(margin + row.last!.x + row.last!.width + 8, layout.rulerX - 12, "\(what): \(actions)")
                }
                let g = ScreenGrid(layout, asksForLink: true, actionRows: rows.count, scale: scale)
                if g.showsSpeed {
                    let last = g.actions + Double(rows.count - 1) * ScreenGrid.actionStep
                    XCTAssertLessThanOrEqual(last + 9, g.speedCaption - 12 * scale, "\(what): \(actions)")
                }
            }
        }
    }

    // MARK: The row under the bike

    func testTheThreeCellsKeepApart() {
        let first = [("Battery low, unverified", 16.0, "Regular"), ("Battery, unverified", 16, "Regular"), ("100 %", 25, "Medium"),
                     ("no reading", 20, "Medium")]
        let second = [("Lights", 16.0, "Regular"), ("Off", 25, "Medium"), ("no reading", 20, "Medium")]
        let third = [("Not recording", 16.0, "Regular"), ("88.88 mi, 10 h 59 min", 16, "Regular"), ("Start ride", 25, "Medium"),
                     ("End ride", 25, "Medium")]
        each { what, layout, scale in
            let g = ScreenGrid(layout, asksForLink: false)
            for (i, cell) in [first, second, third].enumerated() {
                let end = i < 2 ? g.columns[i + 1] - 7 : layout.width - margin
                for (text, size, weight) in cell {
                    XCTAssertLessThanOrEqual(g.columns[i] + width(text, size * scale, weight), end, "\(what): \(text)")
                }
            }
        }
    }

    func testAmpsStayOffTheTyre() {
        each { what, layout, scale in
            let g = ScreenGrid(layout, asksForLink: false)
            for text in ["25.7 A", "under 0.3 A", "charging 12.3 A"] {
                // Where the tyre is at the height of the figures.
                let up = (layout.rulerY(0) - (g.amps - 17 * scale)) / layout.scale
                let half = max(0, 0.318 * 0.318 - up * up).squareRoot()
                XCTAssertLessThanOrEqual(margin + width(text, 25 * scale, "Medium"), layout.rulerX - (0.318 + half) * layout.scale,
                                         "\(what): \(text)")
            }
        }
    }

    func testDisplaySpeedStaysOffTheWheel() {
        each { what, layout, scale in
            for text in ["Display 88.8 mph", "Display 12.8 km/h"] {
                XCTAssertLessThanOrEqual(margin + width(text, 17 * scale, "Medium"), layout.rulerX - 0.645 * layout.scale, "\(what): \(text)")
            }
        }
    }

    // MARK: Entries with a hairline

    func testEntriesFitWithAPieceOfTheirLine() {
        let entries = [
            ("Energy, estimate", "38.1 Wh/mi"), ("Energy, estimate", "no data yet"), ("Range in +2, estimate", "no data yet"),
            ("Range, estimate", "no reading"), ("Range in +4, estimate", "137 km"), ("Volts", "no reading"),
            ("Battery amps", "charging 12.3 A"), ("Watts", "2601 W"), ("Display range", "no reading"),
        ]
        each { what, layout, scale in
            let room = layout.rulerX - 14 - margin
            for (label, value) in entries {
                let used = width(label, 20 * scale) + width(value, 20 * scale, "Medium") + 2 * 8
                XCTAssertLessThanOrEqual(used + 4, room, "\(what): \(label) \(value)")
            }
            for note in ["1 % is about 8.5 Wh, from battery % over GPS distance.", "Needs a 2 % drop and 0.5 mi. 1 % is about 8.5 Wh."] {
                // The view may make it a tenth smaller.
                XCTAssertLessThanOrEqual(width(note, 15 * scale * 0.9), room, "\(what): \(note)")
            }
        }
    }

    // MARK: The buttons for the lock and the cap

    func testEachLockButtonIsTwoLines() {
        each { what, layout, scale in
            // Beside the jaws.
            let room = layout.width - 2 * margin - 44 - 12
            for goal in LockCode.Goal.allCases {
                XCTAssertLessThanOrEqual(width(goal.name, 25 * scale, "Medium"), room, "\(what): \(goal.name)")
                XCTAssertLessThanOrEqual(width(goal.path, 17 * scale), room, "\(what): \(goal.path)")
            }
        }
    }

    // MARK: The line above the caliper, the riding screen

    func testWhyTheLevelIsOffIsOneLine() {
        each { what, layout, scale in
            for text in ["No level without a connection.", "Controls are off: display build 230101, not 221122.",
                         "The wheelie assist has the level now.", "No level read yet.", "Sending the lock code."] {
                XCTAssertLessThanOrEqual(width(text, 17 * scale), layout.width - 2 * margin, "\(what): \(text)")
            }
        }
    }

    func testRidingScreenKeepsLevelAndBatteryApart() {
        for (name, layout) in phones {
            let g = RidingGrid(layout, slots: 2)
            XCTAssertLessThan(width("+4", g.pairSize, "SemiBold") + width("100%", g.pairSize, "SemiBold") + 24,
                              layout.width - 2 * 22, name)
            XCTAssertLessThan(width("Level, no reading", 20, "Medium") + width("Battery, no reading", 20, "Medium") + 16,
                              layout.width - 2 * 22, name)
            XCTAssertLessThan(width("km/h, from the display, unverified", 28, "Medium"), layout.width - 2 * 14, name)
        }
    }

    // MARK: Touch

    func testNamesOnTheRulerDoNotShareATouch() {
        for (name, layout) in phones {
            let places = Place.allCases.sorted { layout.station($0) < layout.station($1) }
            for p in places {
                let band = layout.touchBand(p), at = layout.station(p)
                XCTAssertTrue(band.top < at && at < band.bottom, "\(name) \(p)")
                XCTAssertGreaterThanOrEqual(band.bottom - band.top, 41, "\(name) \(p)")
                XCTAssertLessThanOrEqual(band.bottom - band.top, 44.001, "\(name) \(p)")
            }
            for (a, b) in zip(places, places.dropFirst()) {
                XCTAssertLessThanOrEqual(layout.touchBand(a).bottom, layout.touchBand(b).top + 1e-9, "\(name) \(a) \(b)")
            }
        }
    }
}
