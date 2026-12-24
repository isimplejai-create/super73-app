import Foundation

/// What the app saves between launches, as JSON.
struct AppSettings: Codable, Equatable {
    var unit: SpeedUnit = .mph
    /// Empty = default key (20 bytes of 0xFF).
    var keyHex: String = ""
    var wheelie = WheelieSettings()
    /// The rider confirmed that controller firmware r341 is flashed (gate in front of the wheelie screen).
    /// Earlier builds saved a confirmation for r340 under its own name; it does not count here.
    var acknowledgedR341 = false

    private enum CodingKeys: String, CodingKey {
        case unit, keyHex, wheelie, acknowledgedR341
    }
}

extension AppSettings {
    /// A value that is missing from the saved data gets its default and the others are kept. The decoder Swift
    /// generates would refuse the whole file instead, and the rider would lose the sign-in key with it.
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try saved.decodeIfPresent(SpeedUnit.self, forKey: .unit) { unit = v }
        if let v = try saved.decodeIfPresent(String.self, forKey: .keyHex) { keyHex = v }
        if let v = try saved.decodeIfPresent(WheelieSettings.self, forKey: .wheelie) { wheelie = v }
        if let v = try saved.decodeIfPresent(Bool.self, forKey: .acknowledgedR341) { acknowledgedR341 = v }
    }
}

/// Which build is installed. CI sets CFBundleVersion to its run number and gives the release the same number. A build
/// made anywhere else has the number from project.yml.
enum AppBuild {
    static func label(info: [String: Any]?) -> String {
        "RX Ride build " + (info?["CFBundleVersion"] as? String ?? "unknown")
    }
}
