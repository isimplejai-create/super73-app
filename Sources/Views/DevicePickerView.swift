import SwiftUI

struct DevicePickerView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false

    private var shown: [DiscoveredDisplay] {
        showAll ? model.devices : model.devices.filter { $0.looksLikeDisplay }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    Toggle("Show all named devices", isOn: $showAll)
                } footer: {
                    Text("Bike on, official SUPER73 app fully closed. Displays are recognised by their COMODULE manufacturer data; if yours is not listed, show all devices and pick it.")
                }
                Section("Nearby") {
                    if shown.isEmpty {
                        HStack {
                            ProgressView()
                            Text("Searching...").foregroundColor(.secondary)
                        }
                    }
                    ForEach(shown) { d in
                        Button {
                            model.choose(d)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.name).foregroundColor(.primary)
                                    if d.looksLikeDisplay {
                                        Text("Display\(d.serial.map { " \($0)" } ?? "")").font(.caption).foregroundColor(Palette.ok)
                                    }
                                }
                                Spacer()
                                Text("\(d.rssi) dBm").font(.caption).foregroundColor(.secondary).monospacedDigit()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Choose display")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Search again") { model.link.scan() } }
            }
            .onAppear { model.link.scan() }
            .onDisappear { model.link.stopScan() }
        }
    }
}
