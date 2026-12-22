import SwiftUI

struct RideLogView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmReset = false

    private var unit: SpeedUnit { model.settings.unit }

    var body: some View {
        NavigationView {
            List {
                if let t = model.currentTrip {
                    Section("In progress") { TripRow(trip: t, unit: unit) }
                }
                Section("Rides") {
                    if model.trips.isEmpty {
                        Text("No rides yet. Start one on the Ride tab.").foregroundColor(.secondary)
                    }
                    ForEach(model.trips) { TripRow(trip: $0, unit: unit) }
                        .onDelete { model.deleteTrips(at: $0) }
                }
                Section {
                    ForEach(0..<5, id: \.self) { a in
                        HStack {
                            Text("Assist \(assistLabel(a))")
                            Spacer()
                            Text(model.energy.whPerMile(level: a).map { "\(fmt(unit.energy(whPerMile: $0), 1)) \(unit.energyLabel)" } ?? "not enough data")
                                .foregroundColor(.secondary).monospacedDigit()
                        }
                    }
                    Button("Reset energy estimate", role: .destructive) { confirmReset = true }
                } header: {
                    Text("Energy by assist level (estimate)")
                } footer: {
                    Text("Learned from battery % drops over GPS distance, 1 % = about 8.5 Wh. Each level needs at least 0.5 mi and 2 % before it shows a number. The battery reading is an unverified decode until checked against the bike's screen.")
                }
            }
            .navigationTitle("Rides")
            .confirmationDialog("Reset the learned energy numbers?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { model.resetEnergy() }
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct TripRow: View {
    let trip: Trip
    let unit: SpeedUnit

    private var topSpeed: Double? {
        guard trip.maxSpeedMps > 0 else { return nil }
        return unit == .mph ? Units.mpsToMph(trip.maxSpeedMps) : Units.mpsToKmh(trip.maxSpeedMps)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(trip.start.formatted(date: .abbreviated, time: .shortened)).font(.headline)
            HStack(spacing: 14) {
                Text("\(fmt(unit.distance(meters: trip.meters), 2)) \(unit.distanceLabel)")
                Text(durationText(trip.duration))
                if let used = trip.batteryUsed { Text("battery \(used) %") }
                if let a = trip.mainAssist { Text("mostly \(assistLabel(a))") }
            }
            .font(.subheadline).foregroundColor(.secondary)
            if let s = trip.socStart, let e = trip.socEnd {
                Text("Battery \(s) % to \(e) %, top speed \(fmt(topSpeed, 0)) \(unit.label)")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
