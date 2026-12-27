import SwiftUI
import UIKit

/// Inside the controller: what runs in it, how to unlock the bike, and everything there is to set.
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
            Act("How to unlock") { pit.open(.parkLock) }
            Act("Settings") { pit.openList(.settings) }
            Act("Diagnostics") { pit.open(.diagnostics) }
        }
    }

    private var fact: Fact {
        var fact = Fact(caption: "Controller version", phrase: "not read")
        var assist = "not known"
        switch model.versionStatus {
        case let .accepted(n):
            fact.number = String(n)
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
        if let build = model.blockedBuild, build == model.firmwareRevision {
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
    private var isBusy: Bool { model.wheelieSnap.mode.isActive }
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
                    Act("Forget this display") { model.forgetDevice() }.disabled(isBusy)
                    if isBusy { Words("Not while the wheelie assist is active.", Blade.Size.note) }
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

            Words(AppBuild.label(info: Bundle.main.infoDictionary), Blade.Size.note)
        } foot: {}
    }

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
