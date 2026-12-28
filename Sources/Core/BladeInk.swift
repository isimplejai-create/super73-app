import Foundation

/// The colours of the screens as plain numbers, so that a test can check them. Blade.swift is the only reader.
/// The accents are the levels' own (`SceneEngine.levelColors`), one at a time.
enum BladeInk {
    // Text. All of it is 4.5:1 or better on black.
    static let ink = hex(0xEEF3F6)
    static let muted = hex(0xA3ADB4)
    static let white = hex(0xFFFFFF)
    /// Small words on the riding page, for direct sun.
    static let sun = hex(0xC9CED2)

    // Lines. They are never text.
    static let line = hex(0x77828A)
    static let longMark = hex(0xB9C3CA)
    static let mark = hex(0x5A646B)
    static let shortMark = hex(0x4D565C)
    static let rule = hex(0x3A4248)
    static let measure = hex(0x6D777E)
    static let measureEnd = hex(0xCFD7DC)
    /// The hot end of a mark on the ruler.
    static let spark = SIMD3<Float>(1, 0.98, 0.94)

    // The map. The path gets hotter with the amps: blue, light blue-green, yellow, orange, red. Two that follow each other also
    // differ in brightness, for eyes that do not tell red from green.
    static func band(_ band: AmpBand) -> SIMD3<Float> {
        switch band {
        case .none: return hex(0x8E979D)
        case .under5: return hex(0x3B7BFF)
        case .to15: return hex(0x3FC8BC)
        case .to25: return hex(0xFFEB52)
        case .to40: return hex(0xFFA733)
        case .over40: return hex(0xFF3B30)
        }
    }
    /// The lightest ground of Apple's dark, muted map, as measured in a picture. Only the test needs it.
    static let mapDark = hex(0x1C3E43)
    /// The ground when the map cannot load.
    static let mapPlain = hex(0x121518)

    private static func hex(_ v: Int) -> SIMD3<Float> {
        SIMD3(Float(v >> 16 & 255), Float(v >> 8 & 255), Float(v & 255)) / 255
    }
}

/// WCAG 2 contrast of two sRGB colours, 1 to 21.
enum Contrast {
    static func ratio(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func luminance(_ c: SIMD3<Float>) -> Double {
        func linear(_ v: Float) -> Double {
            let v = Double(v)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.x) + 0.7152 * linear(c.y) + 0.0722 * linear(c.z)
    }
}
