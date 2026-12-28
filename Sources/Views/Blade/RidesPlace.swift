import SwiftUI
import UIKit

/// At the front wheel: the ride in numbers, all the others in a list, and what each level costs.
struct RidesPlace: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var pit: Cockpit
    let layout: BladeLayout
    let column: Bool
    let end: ColumnEnd
    let apart: ApartButton

    private var unit: SpeedUnit { model.settings.unit }
    private var isLocationOff: Bool { model.locationStatus == .denied || model.locationStatus == .restricted }

    var body: some View {
        Group {
            switch pit.here.panel {
            case .rides: RideList(layout: layout, end: end, onBack: { pit.closePanel() })
            case .energy: EnergyList(layout: layout, end: end, onBack: { pit.closePanel() })
            default: front
            }
        }
        .transition(.opacity)
        .animation(Blade.Motion.swap, value: pit.here.panel)
    }

    private var front: some View {
        FactView(fact: fact, layout: layout, column: column, end: end, apart: apart) {
            Entry(label: "Odometer", value: model.odometer.value.map { "\(fmt(unit.distance(meters: Double($0)), 0)) \(unit.distanceLabel)" }
                    ?? "no reading")
                .allowsHitTesting(false)
        } actions: {
            if ride == nil {
                Act("Start ride") {
                    Feel.lock()
                    model.startTrip()
                }
            } else {
                Act("All rides") { pit.openList(.rides) }
            }
            Act("Energy by level") { pit.openList(.energy) }
            if model.currentTrip != nil {
                Act("End ride") {
                    Feel.lock()
                    model.endTrip()
                }
            }
        }
    }

    private var lastNote: String? { model.odometer.isOld ? OldReading.words : nil }

    /// The one that is being recorded, or else the last one.
    private var ride: Trip? { model.currentTrip ?? model.shownTrips.first }

    private var fact: Fact {
        guard let ride else {
            return Fact(phrase: "No rides yet", message: isLocationOff
                ? "Location is off, so a ride would have no distance and no speed. Turn it on in iOS Settings."
                : "Start a ride before you set off. The app keeps its distance, time, top speed and battery amps.",
                lastNote: lastNote)
        }
        return Fact(caption: model.currentTrip == nil ? "Top speed, last ride" : "Top speed, this ride",
                    number: ride.topSpeed(unit).map { fmt($0, 1) }, unit: unit.label, phrase: "not measured",
                    rows: [("Distance, GPS", "\(fmt(unit.distance(meters: ride.meters), 2)) \(unit.distanceLabel)"),
                           ("Time", durationText(ride.duration)),
                           ("Battery used", ride.batteryText ?? "no reading")],
                    note: "battery from the display, unverified", lastNote: lastNote)
    }
}

private extension Trip {
    /// Nil when GPS never told a speed.
    func topSpeed(_ unit: SpeedUnit) -> Double? { maxSpeedMps > 0 ? unit.speed(kmh: Units.mpsToKmh(maxSpeedMps)) : nil }
}

// MARK: - All rides

private struct RideList: View {
    @EnvironmentObject private var model: AppModel
    let layout: BladeLayout
    let end: ColumnEnd
    let onBack: () -> Void
    /// The ride whose actions are out.
    @State private var picked: UUID?
    /// Rides whose file turned out to be damaged.
    @State private var unreadable: Set<UUID> = []
    @State private var shared: SharedFile?
    /// The ride whose CSV could not be written.
    @State private var unwritten: UUID?

    private var unit: SpeedUnit { model.settings.unit }

    var body: some View {
        PanelView(title: "Rides", layout: layout, end: end, onBack: onBack) {
            if let ride = model.currentTrip {
                Words("In progress")
                words(ride)
                Blade.line.frame(height: 1)
            }
            if model.shownTrips.isEmpty && model.bin.rides.isEmpty {
                Words("No rides yet. Start one on Bike.")
            }
            ForEach(model.shownTrips) { ride in
                VStack(alignment: .leading, spacing: 0) {
                    Button { withAnimation(Blade.Motion.shift) { picked = picked == ride.id ? nil : ride.id } } label: { words(ride) }
                        .buttonStyle(EngravedStyle())
                        .accessibilityHint("Shows what you can do with this ride")
                    if picked == ride.id { actions(ride) }
                    Blade.rule.frame(height: 1).padding(.top, 10)
                }
            }
        } foot: {
            if !model.bin.rides.isEmpty { undo }
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .onChange(of: model.road.isOpen) { _, isOpen in if isOpen { shared = nil } }
        // "Undo" is out of sight now.
        .onDisappear { model.emptyBin() }
    }

    private func words(_ ride: Trip) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Words(ride.start.formatted(date: .abbreviated, time: .shortened), Blade.Size.row, .medium, Blade.ink)
            Words(facts(ride))
            if let more = more(ride) { Words(more, Blade.Size.note) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func actions(_ ride: Trip) -> some View {
        let hasAmps = model.ridesWithPower.contains(ride.id) && !unreadable.contains(ride.id)
        Acts {
            if hasAmps { Act("Share amps, CSV") { share(ride) } } else { Words("No amps for this ride.") }
            Act("Delete") {
                Feel.click()
                withAnimation(Blade.Motion.shift) {
                    picked = nil
                    model.deleteTrip(ride.id)
                }
                UIAccessibility.post(notification: .announcement, argument: "Ride deleted. Undo is below the list.")
            }
        }
        if unwritten == ride.id { Words(RideSamples.notWritten, Blade.Size.caption, .medium, Blade.ink) }
    }

    private var undo: some View {
        VStack(alignment: .leading, spacing: 0) {
            Blade.line.frame(height: 1)
            Acts {
                Words(model.bin.rides.count == 1 ? "Ride deleted" : "\(model.bin.rides.count) rides deleted", Blade.Size.action)
                Act("Undo") {
                    Feel.lock()
                    withAnimation(Blade.Motion.shift) { model.undoDelete() }
                }
            }
        }
    }

    private func share(_ ride: Trip) {
        Task {
            guard let samples = await model.recorder.load(ride.id) else {
                unreadable.insert(ride.id)
                return
            }
            shared = SharedFile(csv: samples.csv(), name: ride.csvName())
            unwritten = shared == nil ? ride.id : nil
            if shared == nil { UIAccessibility.post(notification: .announcement, argument: RideSamples.notWritten) }
        }
    }

    private func facts(_ trip: Trip) -> String {
        ["\(fmt(unit.distance(meters: trip.meters), 2)) \(unit.distanceLabel)", durationText(trip.duration),
         trip.batteryUsed.map { "battery \($0) %" }, trip.mainAssist.map { "mostly \(assistLabel($0))" }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func more(_ trip: Trip) -> String? {
        let words = [trip.batteryText.map { "Battery \($0)" }, trip.topSpeed(unit).map { "top speed \(fmt($0, 0)) \(unit.label)" }]
            .compactMap { $0 }.joined(separator: ", ")
        return words.isEmpty ? nil : words.prefix(1).uppercased() + words.dropFirst()
    }
}

// MARK: - Energy

private struct EnergyList: View {
    @EnvironmentObject private var model: AppModel
    let layout: BladeLayout
    let end: ColumnEnd
    let onBack: () -> Void
    @State private var asksForReset = false

    private var unit: SpeedUnit { model.settings.unit }

    var body: some View {
        PanelView(title: "Rides", layout: layout, end: end, onBack: onBack) {
            Words("Energy by assist level (estimate)", Blade.Size.row, .medium, Blade.ink)
            ForEach(0..<5, id: \.self) { a in
                Entry(label: "Assist \(assistLabel(a))",
                      value: model.energy.whPerMile(level: a).map { "\(fmt(unit.energy(whPerMile: $0), 1)) \(unit.energyLabel)" }
                        ?? "not enough data")
            }
            Words("Learned from battery % drops over GPS distance, 1 % = about 8.5 Wh. Each level needs at least 0.5 mi and 2 % "
                + "before it shows a number. The battery reading is an unverified decode until checked against the bike's screen.",
                  Blade.Size.note)
            if asksForReset {
                Words("Reset the learned energy numbers?", Blade.Size.row, .medium, Blade.ink)
                Acts {
                    Act("Reset") {
                        Feel.lock()
                        model.resetEnergy()
                        asksForReset = false
                    }
                    Act("Keep") { asksForReset = false }
                }
            } else {
                Act("Reset energy estimate") { asksForReset = true }
            }
        } foot: {}
        .animation(Blade.Motion.shift, value: asksForReset)
    }
}
