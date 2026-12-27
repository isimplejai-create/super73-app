import Foundation

/// How warm the phone says it is. The names are iOS's own.
enum PhoneHeat: Int, CaseIterable { case nominal, fair, serious, critical }

/// What the drawing may ask of the phone. Only the drawing: readings, recording, the riding screen, the wheelie screen and
/// Bluetooth never ask here.
struct DrawLimit: Equatable {
    var heat = PhoneHeat.nominal
    var isLowPower = false

    /// The most frames a second. 20 is the least at which a flight still takes the time it should, because the engine
    /// counts no frame as more than 0.05 s.
    var rate: Double {
        switch heat {
        case .nominal: return isLowPower ? 60 : 120
        case .fair: return 60
        case .serious: return 30
        case .critical: return 20
        }
    }
    /// A finger on the drawing sees its movement at this rate at least, however hot the phone is. It is never there for long.
    var touchRate: Double { max(rate, 30) }

    /// Depth from the phone's tilt, which also needs the motion sensor.
    var tilts: Bool { heat.rawValue < PhoneHeat.serious.rawValue }
    /// Light on the wire and waves in the battery number. Without it both stand still, and the drawing can rest.
    var flows: Bool { heat != .critical }
    /// Digits roll. Without it the new number is simply there.
    var rolls: Bool { tilts }

    /// Seconds from one picture to the next. The ruler's light moves 8 points a second and the chart 5, so nobody sees the
    /// first two steps. The chart is never slower than the readings, which come every 1.2 s.
    var rulerStep: Double { [1.0 / 20, 1.0 / 15, 1.0 / 8, 1][step] }
    var chartStep: Double { [1.0 / 30, 1.0 / 20, 1.0 / 10, 1][step] }
    private var step: Int { max(heat.rawValue, isLowPower ? 1 : 0) }

    /// For Diagnostics, after "Drawing".
    var words: String {
        if heat != .nominal { return "slower, phone is warm" }
        return isLowPower ? "slower, Low Power Mode" : "full speed"
    }
}

/// Goes down at once, and comes up only as far as the phone has been well for half a minute without a break. A phone at the
/// edge of warm would otherwise change the drawing again and again.
struct DrawKeeper {
    static let patience = 30.0

    private(set) var limit = DrawLimit()
    /// What the phone said last, which holds until it says something else.
    private var told = DrawLimit()
    /// When the phone was last this warm or warmer, for each state.
    private var warm = [Double](repeating: -.infinity, count: PhoneHeat.allCases.count)
    private var saving = -Double.infinity

    /// When to ask the phone again although it says nothing: then the drawing may do more. Nil when nothing is held back.
    var due: Double? {
        var times: [Double] = []
        if limit.heat != told.heat { times.append(warm[limit.heat.rawValue] + Self.patience) }
        if limit.isLowPower != told.isLowPower { times.append(saving + Self.patience) }
        return times.min()
    }

    mutating func hear(_ heat: PhoneHeat, isLowPower: Bool, at t: Double) {
        // What it said before was so until now.
        for i in 0...max(told.heat.rawValue, heat.rawValue) { warm[i] = t }
        if told.isLowPower || isLowPower { saving = t }
        told = DrawLimit(heat: heat, isLowPower: isLowPower)
        let held = PhoneHeat.allCases.last { t - warm[$0.rawValue] < Self.patience } ?? .nominal
        limit = DrawLimit(heat: held, isLowPower: isLowPower || t - saving < Self.patience)
    }
}
