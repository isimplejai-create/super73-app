import Foundation

/// The battery readings kept with one ride.
struct RideSamples: Codable, Equatable {
    /// What a person reads when the file for sharing could not be made.
    static let notWritten = "The CSV could not be written. The iPhone's storage may be full."

    var tripID: UUID
    var samples: [PowerSample]

    /// Time counts from the first reading. A gap is left as a jump in time, with no rows made up.
    func csv() -> String {
        let start = samples.first?.t ?? 0
        let rows = samples.map {
            String(format: "%.1f,%.3f,%.3f,%.1f", $0.t - start, $0.volts, $0.amps, $0.watts)
        }
        return (["time_s,volts,battery_amps,watts"] + rows).joined(separator: "\n")
    }
}
