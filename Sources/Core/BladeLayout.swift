import Foundation

/// The places in the app. Each one is a part of the bike that the camera flies to.
enum Place: String, CaseIterable {
    case bike, power, controller, battery, wheelie, rides
}

/// Where the camera should be: what it looks at, from which side, and where on the screen that point lands.
struct CameraTarget: Equatable {
    /// The point looked at, in bike space.
    var x, y, z: Double
    /// Radians. The bike stands on its rear wheel because the camera lies on its side: roll is a quarter turn.
    var yaw, pitch, roll: Double
    /// How many metres fit across the screen at that point.
    var span: Double
    var fov: Double
    /// Points from the middle of the screen, right and down.
    var sx, sy: Double
}

/// Where the drawing and the ruler are on the screen, in points from the top left (dirs.js, `Blade.layout`).
/// `top` and `bottom` are the safe areas. The mockup had none: its whole stage is what is left between them.
struct BladeLayout: Equatable {
    /// The whole view, safe areas included.
    let width, height: Double
    /// Right edge of the drawing. The ruler and its labels have the 84 points from here to the edge of the screen.
    let rulerX: Double
    /// Points per metre of bike in the Bike place.
    let scale: Double
    /// Height on the screen of the middle of the bike, `middle` metres from the rear axle.
    let centerY: Double
    /// Height on the screen of the level control's line.
    let levelY: Double

    private static let middle = 0.579
    /// What is left between the safe areas.
    let stageTop, stageHeight: Double

    init(width: Double, height: Double, top: Double, bottom: Double) {
        // A view has no size before its first layout. The mockup's smallest stage keeps every number sane.
        self.width = max(280, width)
        self.height = max(360, height)
        stageTop = top
        stageHeight = max(240, self.height - top - bottom)
        rulerX = self.width - 84
        // 52 points above the bike for the top line, 124 below it for the readings and the level.
        scale = min((rulerX - 14) / 1.17, (stageHeight - 176) / 1.83)
        centerY = stageTop + 52 + (stageHeight - 176) / 2
        levelY = stageTop + stageHeight - 50
    }

    /// The ruler is the road stood on end: `meters` forward from the rear axle.
    func rulerY(_ meters: Double) -> Double {
        centerY - (meters - Self.middle) * scale
    }

    /// Where a place's name stands on the ruler: beside its part of the bike.
    func station(_ p: Place) -> Double {
        switch p {
        case .rides: return rulerY(1.168)
        case .wheelie: return rulerY(0.93)
        case .battery: return rulerY(0.70)
        case .controller: return rulerY(0.525)
        case .power: return rulerY(0)
        case .bike: return rulerY(-0.245)
        }
    }

    /// "Map" is no place on the bike but the road ahead of it.
    var mapStation: Double { rulerY(1.4) }

    /// The part of the ruler that takes a touch for a place: 44 points, or up to halfway to the next name.
    func touchBand(_ p: Place) -> (top: Double, bottom: Double) { band(station(p)) }
    var mapBand: (top: Double, bottom: Double) { band(mapStation) }

    private func band(_ at: Double) -> (top: Double, bottom: Double) {
        var top = at - 22, bottom = at + 22
        for other in Place.allCases.map(station) + [mapStation] where other != at {
            let middle = (at + other) / 2
            if middle < at { top = max(top, middle) } else { bottom = min(bottom, middle) }
        }
        return (top, bottom)
    }

    /// Where the camera stands for a place. With the bike apart it follows the place's part to where that has gone.
    func view(_ p: Place, apart: Bool) -> CameraTarget {
        var view = wholeView(p, apart: apart)
        if apart, let part = p.target?.part {
            let away = SceneParts.out[part.rawValue]
            view.x += away.x
            view.y += away.y
            view.z += away.z
        }
        return view
    }

    private func wholeView(_ p: Place, apart: Bool) -> CameraTarget {
        let middleX = rulerX / 2 - width / 2
        // `share` of the stage above its middle, which leaves room for the numbers below.
        func above(_ share: Double) -> Double {
            stageTop + stageHeight / 2 - height / 2 - stageHeight * share
        }
        func target(_ x: Double, _ y: Double, yaw: Double, pitch: Double, span: Double,
                    sx: Double, sy: Double) -> CameraTarget {
            CameraTarget(x: x, y: y, z: 0, yaw: yaw, pitch: pitch, roll: -.pi / 2, span: span, fov: 0.34, sx: sx, sy: sy)
        }
        switch p {
        case .bike:
            let sy = centerY - height / 2
            // Wide enough for every part, all the way off, to stay left of the ruler. The mockup had 1.2.
            return apart
                ? target(0.60, 0.5, yaw: 0.62, pitch: -0.46, span: width / scale * 1.4, sx: middleX + 26, sy: sy)
                : target(Self.middle, 0.5, yaw: 0, pitch: 0, span: width / scale,
                         sx: rulerX - 0.5 * scale - width / 2, sy: sy)
        case .battery:
            return target(0.67, 0.785, yaw: 0.30, pitch: -0.28, span: 0.70, sx: middleX, sy: above(0.24))
        case .controller:
            return target(0.572, 0.525, yaw: 0.3, pitch: -0.28, span: 0.40, sx: middleX, sy: above(0.24))
        case .power:
            return target(0, 0.318, yaw: 0.34, pitch: -0.3, span: 0.56, sx: middleX + 22, sy: above(0.29))
        case .rides:
            return target(1.168, 0.308, yaw: 0.5, pitch: -0.3, span: 1.0, sx: middleX, sy: above(0.24))
        case .wheelie:
            return target(0.85, 0.98, yaw: 0.5, pitch: -0.2, span: 1, sx: middleX, sy: above(0.24))
        }
    }
}
