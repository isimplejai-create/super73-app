import Foundation

/// A list that lies over the drawing, left of the ruler. The place, the ruler and the level control stay.
enum Panel: String {
    case rides, energy, settings

    var place: Place { self == .settings ? .controller : .rides }
}

/// A page that covers the screen, on black.
enum Page: String {
    case connect, key, wheelieSettings, parkLock, diagnostics, ride
}

/// Where the person is in the app, and what that means for the drawing and the riding page.
struct Whereabouts: Equatable {
    private(set) var place = Place.bike
    private(set) var panel: Panel?
    private(set) var page: Page?

    /// The wheelie screen is alone: the drawing is not even there, and nothing may cover STOP.
    var hasScene: Bool { place != .wheelie }
    var blocksRiding: Bool { place == .wheelie }
    /// Nothing of the drawing can be seen.
    var sceneRests: Bool { !hasScene || page != nil }

    /// Going to where you are changes nothing, because the drawing tells its place more than once.
    mutating func go(_ p: Place) {
        guard p != place else { return }
        self = Whereabouts()
        place = p
    }

    mutating func show(_ p: Panel) {
        guard hasScene else { return }
        go(p.place)
        panel = p
        page = nil
    }

    mutating func open(_ p: Page) { if hasScene { page = p } }
    mutating func closePage() { page = nil }
    mutating func closePanel() { panel = nil }

    /// The riding page comes: what lies over the bike goes, so that the bike is there when the ride ends.
    mutating func clear() {
        panel = nil
        page = nil
    }
}
