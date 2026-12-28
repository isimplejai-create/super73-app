import Foundation

/// A route on the riding page: its line on the map and what comes next. Whoever works the route out keeps this up to date
/// (`RouteWalk`). While there is one, the page stays.
struct RoadGuide: Equatable {
    var line: [Spot]
    /// Nil while nobody knows it.
    var turn: NextTurn?
}

struct NextTurn: Equatable {
    var way: TurnWay
    /// One line: the arrow says already which way, so the name of the road is enough.
    var words: String
    /// Nil where there is nothing to count: you are there, or off the route.
    var meters: Double?

    /// As short as it can be read: whole steps, because GPS is not better.
    static func distance(_ meters: Double, isMetric: Bool) -> String {
        let m = max(0, meters)
        func steps(_ v: Double) -> Int {
            let step = v < 100 ? 10.0 : 50
            return Int((v / step).rounded() * step)
        }
        if isMetric { return steps(m) < 1000 ? "\(steps(m)) m" : large(m / 1000) + " km" }
        return steps(m / 0.3048) < 550 ? "\(steps(m / 0.3048)) ft" : large(m / 1609.344) + " mi"
    }

    private static func large(_ v: Double) -> String { String(format: v < 9.95 ? "%.1f" : "%.0f", v) }
}

/// The arrow of a turn.
enum TurnWay: String, CaseIterable {
    case straight, slightLeft, slightRight, left, right, sharpLeft, sharpRight, back, arrive
    /// The bike is not on the route.
    case off

    /// `degrees`: how far the road bends, clockwise.
    init(degrees: Double) {
        guard degrees.isFinite else {
            self = .straight
            return
        }
        var bend = degrees.truncatingRemainder(dividingBy: 360)
        if bend > 180 { bend -= 360 }
        if bend < -180 { bend += 360 }
        switch abs(bend) {
        case ..<20: self = .straight
        case ..<60: self = bend > 0 ? .slightRight : .slightLeft
        case ..<120: self = bend > 0 ? .right : .left
        case ..<170: self = bend > 0 ? .sharpRight : .sharpLeft
        default: self = .back
        }
    }

    /// For VoiceOver.
    var spoken: String {
        switch self {
        case .straight: return "straight on"
        case .slightLeft: return "slightly left"
        case .slightRight: return "slightly right"
        case .left: return "left"
        case .right: return "right"
        case .sharpLeft: return "sharp left"
        case .sharpRight: return "sharp right"
        case .back: return "turn around"
        case .arrive: return "to the end"
        case .off: return "off the route"
        }
    }
}

extension NextTurn {
    /// For VoiceOver.
    func spoken(isMetric: Bool) -> String {
        meters.map { "In \(Self.distance($0, isMetric: isMetric)), \(way.spoken), \(words)" } ?? words
    }
}

/// What the map's part of the page says when it is not only a map.
enum RoadWords {
    static let back = "Back to the map"
    static let noSignal = "The map needs signal. Your path and position still work."
    static let noSignalPast = "The map needs signal. The path is still here."
    static let old = "Old position. GPS has nothing new."
    static let waiting = "Waiting for GPS."
    /// In the band, until the bike has reached the route for the first time.
    static let toRoute = "Ride to the route"
    static let off = "Location is off, so there is no map and no GPS speed. The other numbers still work."
}
