import XCTest

/// The longest real words of Rides, Controller and their lists, left of the ruler, at the usual size and at the largest
/// one that is still placed around the bike.
final class FactWidthTests: XCTestCase {
    private let phones: [(String, BladeLayout)] = [
        ("SE", BladeLayout(width: 375, height: 667, top: 20, bottom: 0)),
        ("16 Pro", BladeLayout(width: 402, height: 874, top: 62, bottom: 34)),
    ]

    private func each(_ check: (_ what: String, _ layout: BladeLayout, _ room: Double, _ scale: Double) -> Void) {
        for (name, layout) in phones {
            for scale in [1.0, TextFit.mostPlaced] { check("\(name) at \(scale)", layout, layout.rulerX - 14 - ScreenGrid.margin, scale) }
        }
    }

    private func width(_ text: String, _ size: Double, _ weight: String = "Regular") -> Double {
        FontWidths.width(text, size, weight)
    }

    func testEntriesKeepAPieceOfTheirLine() {
        let entries = [
            ("Distance, GPS", "188.88 km"), ("Time", "10 h 59 min"), ("Battery used", "100 to 12 %"), ("Odometer", "no reading"),
            ("Variant", "not read"), ("Display build", "221122"), ("For the wheelie assist", "not accepted"),
            ("Location", "not asked yet"), ("Assist +4", "not enough data"),
        ]
        each { what, _, room, scale in
            for (label, value) in entries {
                XCTAssertLessThanOrEqual(width(label, 20 * scale) + width(value, 20 * scale, "Medium") + 3 * 8, room, "\(what): \(label)")
            }
            // With the marker of a door at the end.
            for (label, value) in [("Sign-in key", "not complete"), ("Wheelie settings", "34°, 100 %")] {
                XCTAssertLessThanOrEqual(width(label, 20 * scale) + width(value, 20 * scale, "Medium") + 4 * 8 + 7 * scale, room,
                                         "\(what): \(label)")
            }
        }
    }

    /// It has a line of its own: beside "Remembered" 17 wide letters do not fit.
    func testTheLongestNameFitsOnItsLine() {
        each { what, layout, room, scale in
            let name = "MMMMMMMMMMMMMMMMM"
            XCTAssertLessThanOrEqual(width(name, 20 * scale, "Medium"), room, what)
            XCTAssertLessThanOrEqual(width(name, 20 * scale, "Medium") + 12 + width("-100 dBm", 15 * scale),
                                     layout.width - 2 * ScreenGrid.margin, "\(what): in the list of displays")
        }
    }

    func testActionsStayLeftOfTheRuler() {
        each { what, _, room, scale in
            for row in [["All rides", "Energy by level", "End ride"], ["Start ride", "Energy by level"],
                        ["Lock and cap", "Settings", "Diagnostics"]] {
                let wide = row.reduce(0) { $0 + max(44, width($1, 20 * scale, "Medium")) } + FactGrid.between * Double(row.count - 1)
                XCTAssertLessThanOrEqual(wide, room, "\(what): \(row)")
            }
            for row in [["Share amps, CSV", "Delete"], ["2 rides deleted", "Undo"], ["Reset", "Keep"]] {
                let wide = row.reduce(0) { $0 + max(44, width($1, 20 * scale, "Medium")) } + 20 * Double(row.count - 1)
                XCTAssertLessThanOrEqual(wide, room, "\(what): \(row)")
            }
        }
    }

    func testUnitsStandBesideTheirLabel() {
        each { what, _, room, scale in
            let picks = ["mph", "km/h"].reduce(0) { $0 + max(44, width($1, 20 * scale, "SemiBold")) }
            XCTAssertLessThanOrEqual(width("Units", 20 * scale) + picks + 40, room, what)
        }
    }

    func testFivePowersStandInOneRowOfAPage() {
        each { what, layout, _, scale in
            let picks = ["50 %", "62 %", "75 %", "88 %", "100 %"].reduce(0) { $0 + max(44, width($1, 20 * scale, "SemiBold")) }
            XCTAssertLessThanOrEqual(picks + 4 * 20, layout.width - 2 * ScreenGrid.margin, what)
        }
    }

    func testNumberAndUnitFit() {
        each { what, layout, room, _ in
            for (number, unit) in [("31.0", "mph"), ("104.6", "km/h"), ("346", "")] {
                let size = FactGrid(layout).size(of: number, room: room, unit: width(unit, 38))
                XCTAssertLessThanOrEqual(TextFit.slots(number, atLeast: 1) * TextFit.digit * size + (unit.isEmpty ? 0 : 8 + width(unit, 38)),
                                         room, "\(what): \(number) \(unit)")
                XCTAssertGreaterThan(size, 90, what)
            }
        }
    }

    func testOneLineNotes() {
        each { what, _, room, scale in
            for note in ["battery from the display, unverified", "Not 221122: this app sends nothing to it."] {
                XCTAssertLessThanOrEqual(width(note, 15 * scale), room, "\(what): \(note)")
            }
            for caption in ["Top speed, last ride", "Top speed, this ride", "Controller version"] {
                XCTAssertLessThanOrEqual(width(caption, 20 * scale), room, "\(what): \(caption)")
            }
            XCTAssertLessThanOrEqual(width("No rides yet", ScreenGrid.phrase, "Medium"), room, what)
        }
    }

    /// After a disconnect the odometer and the display's build say where they are from: a line under the odometer, above the
    /// actions, and the note of Controller.
    func testWhereAnOldReadingIsFrom() {
        each { what, layout, room, scale in
            let g = FactGrid(layout)
            XCTAssertLessThanOrEqual(width(OldReading.words, 15 * scale), room, what)
            XCTAssertGreaterThanOrEqual(g.lastNote - 0.69 * 15 * scale, g.last + 0.2 * 20 * scale - 1.5, what)
            XCTAssertLessThanOrEqual(g.lastNote + 0.2 * 15 * scale, g.actions - 0.69 * 20 * scale, what)
            for note in [OldReading.build(isBlocked: false), OldReading.build(isBlocked: true)] {
                XCTAssertTrue(note.contains(OldReading.words))
                XCTAssertLessThanOrEqual(width(note, 15 * scale), room, "\(what): \(note)")
            }
        }
    }

    func testMessageInPlaceOfTheLinesStaysAboveTheLast() {
        each { what, layout, room, scale in
            let g = FactGrid(layout)
            for text in ["Location is off, so a ride would have no distance and no speed. Turn it on in iOS Settings.",
                         "Start a ride before you set off. The app keeps its distance, time, top speed and battery amps."] {
                let lines = LineBreaks.lines(text.split(separator: " ").map { width(String($0), 17 * scale) },
                                             space: LineBreaks.space * 17 * scale, width: room)
                let bottom = g.row(0) + Double(lines.count - 1) * LineBreaks.step * 17 * scale + 4
                XCTAssertLessThanOrEqual(bottom, g.last - 14 * scale, "\(what), \(lines.count) lines")
            }
        }
    }

    /// Two lines, on the chart just above "Share CSV", or under a ride.
    func testWhyThereIsNoCSV() {
        each { what, layout, room, scale in
            let lines = LineBreaks.lines(RideSamples.notWritten.split(separator: " ").map { width(String($0), 17 * scale, "Medium") },
                                         space: LineBreaks.space * 17 * scale, width: room)
            XCTAssertLessThanOrEqual(lines.count, 2, what)
            let chart = ScreenGrid(layout, asksForLink: false).chart
            XCTAssertGreaterThan(ScreenGrid.notWritten(chart, scale: scale) - 17 * scale, chart.y0, what)
        }
    }

    // MARK: Larger text, in one column and on the pages

    /// The text sizes of iOS as they really arrive, from the second step above the usual one to where names and values stop
    /// standing beside each other. (An environment value of 1 came in whole pixels, so few of these were ever seen.)
    private let columnScales = [1.18, 1.24, TextFit.mostBeside]

    private func eachColumn(_ check: (_ what: String, _ layout: BladeLayout, _ room: Double, _ scale: Double) -> Void) {
        for (name, layout) in phones {
            for scale in columnScales {
                XCTAssertTrue(TextFit.needsColumn(scale: scale))
                check("\(name) at \(scale)", layout, layout.rulerX - 14 - ScreenGrid.margin, scale)
            }
        }
    }

    /// The value may take more lines, but no word of it is cut.
    private func least(_ label: String, _ value: String, _ scale: Double) -> Double {
        width(label, 20 * scale) + 3 * 8 + value.split(separator: " ").map { width(String($0), 20 * scale, "Medium") }.max()!
    }

    func testEntriesOfTheColumnKeepTheirWordsWhole() {
        eachColumn { what, layout, room, scale in
            for (label, value) in [
                ("Distance, GPS", "188.88 km"), ("Time", "10 h 59 min"), ("Battery used", "100 to 12 %"), ("Odometer", "no reading"),
                ("Variant", "not read"), ("Display build", "221122"), ("For the wheelie assist", "not accepted"),
                ("Location", "not asked yet"), ("Assist +4", "not enough data"), ("Remembered display", "none"),
                ("Energy, estimate", "38.1 Wh/mi"), ("Range in +2, estimate", "137 km"), ("Range in +4, estimate", "no data yet"),
                ("Battery amps", "charging 12.3 A"), ("Display range", "no reading"),
            ] {
                XCTAssertLessThanOrEqual(least(label, value, scale), room, "\(what): \(label) \(value)")
            }
            for (label, value) in [("Sign-in key", "not complete"), ("Wheelie settings", "34°, 100 %")] {
                XCTAssertLessThanOrEqual(least(label, value, scale) + 8 + 7 * scale, room, "\(what): \(label)")
            }
            // On a page, the second one with its minus and plus.
            let page = layout.width - 2 * ScreenGrid.margin
            XCTAssertLessThanOrEqual(least("Controller version, raw", "0x0000015A", scale), page, what)
            XCTAssertLessThanOrEqual(least("Limit angle", "34°", scale) + 2 * (44 + 4), page, what)
        }
    }

    func testActionsOfTheColumnStandBesideEachOtherOnlyWhereTheyFit() {
        eachColumn { what, layout, room, scale in
            func beside(_ row: [String], _ weight: String = "Medium") -> Double {
                row.reduce(0) { $0 + max(44, width($1, 20 * scale, weight)) } + 20 * Double(row.count - 1)
            }
            for row in [["Share amps, CSV", "Delete"], ["2 rides deleted", "Undo"], ["Reset", "Keep"], ["Units", "mph", "km/h"]] {
                XCTAssertLessThanOrEqual(beside(row, "SemiBold"), room, "\(what): \(row)")
            }
            XCTAssertLessThanOrEqual(beside(["50 %", "62 %", "75 %", "88 %", "100 %"], "SemiBold"),
                                     layout.width - 2 * ScreenGrid.margin, what)
        }
    }
}
