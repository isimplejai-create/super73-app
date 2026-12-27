import Foundation

// What the screens say about a ride.

func durationText(_ s: TimeInterval) -> String {
    let m = Int(s) / 60, h = m / 60
    return h > 0 ? "\(h) h \(m % 60) min" : "\(m) min"
}

extension Trip {
    /// Nil unless the battery was read at the start and at the end.
    var batteryText: String? {
        guard let a = socStart, let b = socEnd else { return nil }
        return "\(a) to \(b) %"
    }

    /// The name of its CSV file, in plain letters, digits and hyphens, whatever language the phone speaks.
    func csvName(in zone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "yyyy-MM-dd-HHmm"
        return "RX-ride-\(format.string(from: start)).csv"
    }
}
