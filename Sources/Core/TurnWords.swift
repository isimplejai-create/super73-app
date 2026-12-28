import Foundation

/// Makes Apple's sentence for a turn short enough to be read while riding. The arrow says which way, so the name of the road is
/// enough. MapKit does not give that name by itself, and its sentence comes in the phone's language, so only sentences that are
/// known word for word are made shorter. All others stay as they are, and are cut at their end where they do not fit.
enum TurnWords {
    enum Side { case left, right, back }

    /// Words that may stand before the name of the road. One more word, and the sentence says something else as well.
    private static let turning: Set<String> = [
        "turn", "bear", "keep", "veer", "make", "a", "slight", "slightly", "sharp", "sharply", "left", "right", "continue", "straight", "at",
        "the", "fork", "end", "of", "road", "traffic", "light", "lights", "u-turn", "to", "stay", "take",
        "roundabout",
    ]
    private static let exits = ["first": "1st", "second": "2nd", "third": "3rd", "fourth": "4th", "fifth": "5th", "sixth": "6th",
                                "1st": "1st", "2nd": "2nd", "3rd": "3rd", "4th": "4th", "5th": "5th", "6th": "6th"]

    static func short(_ said: String) -> String {
        guard let (head, name) = split(said) else { return said }
        if head.allSatisfy(turning.contains) { return name }
        return exit(head).map { "\($0) exit, \(name)" } ?? said
    }

    /// Left or right, where the sentence begins with that and says nothing after it.
    static func side(_ said: String) -> Side? {
        let head: [String]
        if let parts = split(said) {
            head = parts.head
        } else {
            guard !said.contains(" onto "), !said.contains(" on ") else { return nil }
            head = words(said)
        }
        guard head.allSatisfy(turning.contains) else { return nil }
        if head.contains("u-turn") { return .back }
        switch (head.contains("left"), head.contains("right")) {
        case (true, false): return .left
        case (false, true): return .right
        default: return nil
        }
    }

    /// The road goes on somewhere else than where the bike enters the circle.
    static func isRound(_ said: String) -> Bool { split(said).flatMap { exit($0.head) } != nil }

    /// "At the roundabout, take the second exit"
    private static func exit(_ head: [String]) -> String? {
        for circle in [["roundabout"], ["traffic", "circle"], ["rotary"]] where head.count == circle.count + 6 {
            let n = circle.count + 4
            if head == ["at", "the"] + circle + ["take", "the", head[n], "exit"] { return exits[head[n]] }
        }
        return nil
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
    }

    /// What stands before the name of the road, and the name. Nil if there is not exactly one place for it.
    private static func split(_ said: String) -> (head: [String], name: String)? {
        var head: String, name: String
        let onto = said.components(separatedBy: " onto ")
        if onto.count == 2 {
            (head, name) = (onto[0], onto[1])
        } else if onto.count == 1, let start = ["Continue on ", "Continue straight on ", "Continue to stay on ", "Continue straight to stay on "]
            .first(where: said.hasPrefix) {
            (head, name) = ("continue", String(said.dropFirst(start.count)))
        } else { return nil }
        // Where the road leads to is not its name.
        let toward = name.components(separatedBy: " toward")
        if toward.count == 2 { name = toward[0] }
        head = head.trimmingCharacters(in: .whitespaces)
        name = name.trimmingCharacters(in: .whitespaces)
        // A second thing to do is not left out.
        let more = [",", ";", " then ", " and turn ", " and keep ", " and bear ", " and make ", " and take ", " and immediately ", " and continue "]
        guard !head.isEmpty, !name.isEmpty, !more.contains(where: (name + " ").contains) else { return nil }
        return (words(head), name)
    }
}

/// How far a route bends at a place, from its own line.
struct RouteBends {
    /// Metres before and after the place that tell the two directions. The corner itself is left out.
    private static let near = 4.0, far = 24.0
    /// The same after a roundabout, counted from where the bike enters it.
    private static let nearRound = 60.0, farRound = 85.0

    private let line: [Spot]
    private let along: [Double]

    init(_ line: [Spot]) {
        self.line = line
        var along: [Double] = [], sum = 0.0
        for (i, s) in line.enumerated() {
            if i > 0 { sum += line[i - 1].meters(to: s) }
            along.append(sum)
        }
        self.along = along
    }

    /// Degrees to the right, so many metres along the route. 0 where the line begins or ends.
    func degrees(at: Double, isRound: Bool = false) -> Double {
        guard let end = along.last, at > 1, end - at > 1 else { return 0 }
        let (near, far) = isRound ? (Self.nearRound, Self.farRound) : (Self.near, Self.far)
        guard let come = heading(at - Self.far, at - min(Self.near, at / 2)),
              let go = heading(at + min(near, (end - at) / 2), at + far) else { return 0 }
        var bend = go - come
        if bend > 180 { bend -= 360 }
        if bend < -180 { bend += 360 }
        return bend
    }

    /// The arrow. Where Apple says a side, the arrow never points to the other one.
    func way(at meters: Double, said: String) -> TurnWay {
        let degrees = degrees(at: meters, isRound: TurnWords.isRound(said)), way = TurnWay(degrees: degrees)
        switch TurnWords.side(said) {
        case .back: return .back
        case .left: return agree(degrees < -5 ? way : .straight, said, .left, .slightLeft)
        case .right: return agree(degrees > 5 ? way : .straight, said, .right, .slightRight)
        case nil: return way
        }
    }

    private func agree(_ way: TurnWay, _ said: String, _ turn: TurnWay, _ slight: TurnWay) -> TurnWay {
        way != .straight ? way : ["slight", "keep", "bear", "veer"].contains(where: said.lowercased().contains) ? slight : turn
    }

    func spot(_ meters: Double) -> Spot {
        let m = min(max(0, meters), along[along.count - 1])
        let i = max(1, along.firstIndex { $0 >= m } ?? along.count - 1), a = along[i - 1], b = along[i]
        let k = b > a ? (m - a) / (b - a) : 0
        return Spot(lat: line[i - 1].lat + k * (line[i].lat - line[i - 1].lat), lon: line[i - 1].lon + k * (line[i].lon - line[i - 1].lon))
    }

    private func heading(_ from: Double, _ to: Double) -> Double? {
        let a = spot(from), b = spot(to)
        let north = b.lat - a.lat, east = (b.lon - a.lon) * cos(a.lat * .pi / 180)
        return north == 0 && east == 0 ? nil : atan2(east, north) * 180 / .pi
    }
}

enum RouteSteps {
    /// Apple gives each step a sentence and a piece of the route, which leads up to what the sentence says: that is to be done where
    /// the piece ends. Its text does not say so, but real answers do (Sources/Scene/RouteCheck.swift). A step without words or
    /// without a line has nothing to say.
    static func places(_ steps: [(words: String, line: [Spot])]) -> [RouteWalk.Step] {
        steps.compactMap { step in
            guard let at = step.line.last, step.words.contains(where: { !$0.isWhitespace }) else { return nil }
            return RouteWalk.Step(words: step.words, at: at)
        }
    }
}
