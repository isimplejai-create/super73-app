import SwiftUI

/// Finds displays nearby and remembers the one you tap.
struct ConnectPage: View {
    @EnvironmentObject private var model: AppModel
    let accent: Color
    let onBack: () -> Void
    @State private var showsAll = false
    /// Counts the searches, so that each one gets its own 20 s.
    @State private var search = 0
    @State private var isOver = false

    /// How long `BikeLink.scan` listens.
    private static let seconds = 20.0

    private var shown: [DiscoveredDisplay] {
        showsAll ? model.devices : model.devices.filter { $0.looksLikeDisplay }
    }

    var body: some View {
        PageView(title: "Choose display", onBack: onBack) {
            Words("Bike on, official SUPER73 app fully closed. Displays are recognised by their COMODULE manufacturer data; if "
                + "yours is not listed, show all devices and pick it.")
            Toggle(isOn: $showsAll) { Words("Show all named devices", Blade.Size.row, .regular, Blade.ink) }
                .toggleStyle(BoltStyle(accent: accent))
            Blade.rule.frame(height: 1)
            Words("Nearby", Blade.Size.row, .medium, Blade.ink).accessibilityAddTraits(.isHeader)
            if shown.isEmpty { Words(emptyWords) }
            if let why = model.linkHold { Words(why, Blade.Size.caption, .medium, Blade.ink) }
            ForEach(shown) { d in
                Button {
                    model.choose(d)
                    onBack()
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Name(text: d.name)
                            Spacer(minLength: 0)
                            Words("\(d.rssi) dBm", Blade.Size.note).fixedSize()
                        }
                        if d.looksLikeDisplay { Words("Display\(d.serial.map { " \($0)" } ?? "")") }
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(EngravedStyle())
                .disabled(model.linkHold != nil)
                Blade.rule.frame(height: 1)
            }
        } side: {
            Act("Search again") {
                Feel.click()
                search += 1
                model.link.scan()
            }
        }
        .onAppear { model.link.scan() }
        .onDisappear { model.link.stopScan() }
        .task(id: search) {
            isOver = false
            try? await Task.sleep(for: .seconds(Self.seconds))
            if !Task.isCancelled { isOver = true }
        }
    }

    private var emptyWords: String {
        switch model.phase {
        case .poweredOff, .unauthorized, .unsupported: return model.phase.label + "."
        default: return isOver ? "Nothing found. Bring the phone closer to the bike, then search again." : "Searching..."
        }
    }
}
