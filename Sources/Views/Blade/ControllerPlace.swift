import SwiftUI
import UIKit

/// Inside the controller: what runs in it, its lock and speed cap, and everything there is to set.
struct ControllerPlace: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var pit: Cockpit
    let layout: BladeLayout
    let accent: Color
    let column: Bool
    let end: ColumnEnd
    let apart: ApartButton

    var body: some View {
        Group {
            if pit.here.panel == .settings {
                SettingsList(pit: pit, layout: layout, accent: accent, end: end)
            } else {
                front
            }
        }
        .transition(.opacity)
        .animation(Blade.Motion.swap, value: pit.here.panel)
    }

    private var front: some View {
        FactView(fact: fact, layout: layout, column: column, end: end, apart: apart) {
            Door(label: "Sign-in key", value: keyState) { pit.open(.key) }
        } actions: {
            Act("Lock and cap") { pit.open(.parkLock) }
            Act("Settings") { pit.openList(.settings) }
            Act("Diagnostics") { pit.open(.diagnostics) }
        }
    }

    private var fact: Fact {
        var fact = Fact(caption: "Controller version", phrase: "not read")
        var assist = "not known"
        switch model.versionStatus {
        case let .accepted(n):
            fact.number = String(AmpLimit.firmware(n))
            assist = "accepted"
        case let .other(n):
            fact.number = String(n)
            assist = "not accepted"
        case .unknown: fact.phrase = "not readable"
        case nil: break
        }
        fact.rows = [("Variant", model.controllerVariant.map(String.init) ?? "not read"),
                     ("Display build", model.firmwareRevision ?? "not read"),
                     ("For the wheelie assist", assist)]
        if model.build.isOld {
            fact.note = OldReading.build(isBlocked: model.blockedBuild != nil)
        } else if model.blockedBuild != nil {
            fact.note = "Not 221122: this app sends nothing to it."
        }
        return fact
    }

    /// Never the key itself.
    private var keyState: String {
        if model.phase == .signInRefused { return "refused" }
        if !model.keyIsValid { return "not complete" }
        return model.settings.keyHex.allSatisfy(\.isWhitespace) ? "factory key" : "your own"
    }
}

// MARK: - Settings

private struct SettingsList: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    let pit: Cockpit
    let layout: BladeLayout
    let accent: Color
    let end: ColumnEnd

    private var wheelie: WheelieSettings { model.settings.wheelie }
    private var isLocationOff: Bool { model.locationStatus == .denied || model.locationStatus == .restricted }

    var body: some View {
        PanelView(title: "Settings", layout: layout, end: end, onBack: { pit.closePanel() }) {
            Acts {
                Words("Units", Blade.Size.row)
                ForEach(SpeedUnit.allCases) { unit in
                    Pick(text: unit.label, isPicked: model.settings.unit == unit, accent: accent) { model.settings.unit = unit }
                }
            }
            Door(label: "Wheelie settings", value: "\(wheelie.limitDeg)°, \(wheelie.maxPercent) %") { pit.open(.wheelieSettings) }
            Blade.rule.frame(height: 1)

            VStack(alignment: .leading, spacing: 0) {
                if let name = model.rememberedName {
                    Words("Remembered display", Blade.Size.row)
                    Name(text: name)
                    Act("Forget this display") { model.forgetDevice() }.disabled(model.linkHold != nil)
                    if let why = model.linkHold { Words(why, Blade.Size.note, .medium, Blade.ink) }
                } else {
                    Entry(label: "Remembered display", value: "none")
                }
            }
            Blade.rule.frame(height: 1)

            VStack(alignment: .leading, spacing: 0) {
                Entry(label: "Location", value: locationText)
                if isLocationOff { Words("No GPS speed, distance or range without it.", Blade.Size.note) }
                if model.locationStatus == .notDetermined { Act("Allow location") { model.requestLocation() } }
                if model.locationStatus == .denied { Act("Open iOS Settings", action: openSettings) }
            }
            Blade.rule.frame(height: 1)

            VStack(alignment: .leading, spacing: 8) {
                Words("Amp limit", Blade.Size.row)
                ForEach(Self.ampLimit, id: \.self) { Words($0) }
            }
            Blade.rule.frame(height: 1)

            VStack(alignment: .leading, spacing: 8) {
                Words("Rides and maps", Blade.Size.row)
                ForEach(Self.maps, id: \.self) { Words($0) }
            }
            Blade.rule.frame(height: 1)

            Words(AppBuild.label(info: Bundle.main.infoDictionary), Blade.Size.note)
        } foot: {}
    }

    private static let ampLimit = [
        "With controller firmware r350 you can set the most battery amps on the riding page: about 10, 15, 20 or 30 amps, or Full. A hard twist can go over for a second or two. The bike goes slower and uses less. The app sends it, and the page shows what the bike reports.",
        "A lower limit counts at once. A higher one counts when you let go of the throttle and stop pedalling. The bike keeps the limit until it is switched off, also without the phone. Then it is Full again.",
        "The wheelie assist and the limit never run together. ARM sets Full, and it stays Full afterwards.",
    ]

    private static let maps = [
        "The app records the path of a ride only while the ride runs, also with the phone locked. The path stays on this iPhone, is kept out of backups, and goes when you delete the ride.",
        "Maps, search and directions come from Apple. Apple gets the part of the map you look at, the words you search for, and the two ends of a route. It never gets your path.",
        "Maps that you downloaded in Apple Maps cannot be used here. Without signal you still see your path and position.",
        "A ride that you forget to end is over by itself 24 hours after the bike was last ridden.",
    ]

    private var locationText: String {
        switch model.locationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return "allowed"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "not asked yet"
        @unknown default: return "unknown"
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}
