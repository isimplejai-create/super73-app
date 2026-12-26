import CoreText
import Metal
import UIKit

/// The battery percentage as a picture: white figures on black, one byte a dot. The shader gives them their colour,
/// so this is only made again when the number changes.
struct FigurePicture {
    let percent: Int
    let shape: FigureShape
    let texture: MTLTexture

    private static let side = 1024

    init?(_ percent: Int, device: MTLDevice) {
        let side = Self.side, size = CGFloat(side)
        let text = Array(String(percent).utf16)
        let name = "SairaExtraCondensed-SemiBold" as CFString
        // Asked at a size of 1000, because the shape wants to know them for a size of 1.
        let sample = CTFontCreateWithName(name, 1000, nil)
        let shape = FigureShape(digits: text.count,
                                digitWidth: Self.glyphs(for: Array("0".utf16), in: sample).widths[0] / 1000,
                                capHeight: Double(CTFontGetCapHeight(sample)) / 1000)
        let font = CTFontCreateWithName(name, size * CGFloat(shape.fontSize), nil)
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.setFillColor(gray: 1, alpha: 1)
        let (glyphs, widths) = Self.glyphs(for: text, in: font)
        // This context's y runs up, the shape's down.
        let places = text.indices.map {
            CGPoint(x: size * CGFloat(shape.middle(of: $0)) - CGFloat(widths[$0]) / 2,
                    y: size * CGFloat(1 - shape.bottom))
        }
        CTFontDrawGlyphs(font, glyphs, places, glyphs.count, context)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: side, height: side,
                                                                  mipmapped: false)
        guard let dots = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        // The context's first row in memory is its top one, as the texture's is.
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: dots, bytesPerRow: side)
        self.percent = percent
        self.shape = shape
        self.texture = texture
    }

    private static func glyphs(for text: [UniChar], in font: CTFont) -> (glyphs: [CGGlyph], widths: [Double]) {
        var glyphs = [CGGlyph](repeating: 0, count: text.count)
        var sizes = [CGSize](repeating: .zero, count: text.count)
        CTFontGetGlyphsForCharacters(font, text, &glyphs, text.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &sizes, text.count)
        return (glyphs, sizes.map { Double($0.width) })
    }
}
