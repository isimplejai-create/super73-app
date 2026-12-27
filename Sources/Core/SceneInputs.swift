import Foundation

// What goes into the scene and what comes out of it.

/// What the scene needs to know from outside, once per frame.
struct SceneInputs {
    /// Watts the battery gives. Nil when there is no reading: then the wire is dark.
    var watts: Double?
    /// The level the bike reports.
    var level: Int
    /// Where the level control's jaws are while a finger holds them.
    var previewLevel: Double?
    /// Tilt of the phone away from how it is usually held, about -1.4 to 1.4; 1 is 22 degrees.
    var tiltX, tiltY: Double
    var reduceMotion: Bool
    /// False on a phone that is too hot: then the light on the wire stands still.
    var flows = true
}

/// A finger on the drawing, in points from the top left.
struct SceneTouch {
    enum Phase { case began, moved, ended, cancelled }
    var phase: Phase
    /// The same number from `began` to `ended`, different for fingers that are down together.
    var id: Int
    var x, y: Double
}

enum SceneEvent: Equatable {
    case went(Place), apart(Bool)
    /// One spoke mark of the turning rear wheel went by, 18 to a turn.
    case spoke
    /// The motor's rings clicked over because the level in hand changed.
    case detent
    /// The cutting line passed one of its 5 cm marks.
    case cutMoved
    case openingDone
}
