import CoreGraphics
import CoreText
import Foundation
import Metal

/// Words as textures, so a name can glow inside the scene and be part of an exported picture.
struct LightRideLabel {
    let texture: MTLTexture
    /// Width by height.
    let aspect: Float

    /// `lines` are centred below each other; long names break into two lines.
    init?(_ text: String, device: MTLDevice, queue: MTLCommandQueue, heavy: Bool = false) {
        let size: CGFloat = heavy ? 220 : 92, limit: CGFloat = 1_000, padding: CGFloat = heavy ? 70 : 46
        let system = CTFontCreateUIFontForLanguage(heavy ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let weight = [kCTFontTraitsAttribute: [kCTFontWeightTrait: heavy ? 0.56 : 0.3]] as CFDictionary
        let font = CTFontCreateCopyWithAttributes(system, size, nil, CTFontDescriptorCreateWithAttributes(weight))
        var alignment = CTTextAlignment.center
        let paragraph = withUnsafeMutablePointer(to: &alignment) { pointer in
            withUnsafePointer(to: CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: pointer)) {
                CTParagraphStyleCreate($0, 1)
            }
        }
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 1, alpha: 1), kCTParagraphStyleAttributeName: paragraph] as CFDictionary
        guard !text.isEmpty, let string = CFAttributedStringCreate(nil, text as CFString, attributes) else { return nil }
        let setter = CTFramesetterCreateWithAttributedString(string)
        var fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: limit, height: size * 2.6), nil)
        // Two lines of about the same length, no single word below.
        if fit.height > size * 1.6 {
            for share in stride(from: 0.95, to: 0.5, by: -0.05) {
                var shown = CFRange()
                let narrow = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: limit * share, height: size * 2.6), &shown)
                guard shown.length == CFAttributedStringGetLength(string), narrow.height <= fit.height + 1 else { break }
                fit = narrow
            }
        }
        let width = Int((fit.width + 2 * padding).rounded(.up)), height = Int((fit.height + 2 * padding).rounded(.up))
        var pixels = [UInt8](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            let box = CGRect(x: padding, y: padding, width: fit.width + 1, height: fit.height + 1)
            CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: box, transform: nil), nil), context)
            return true
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: true)
        guard isDrawn, let texture = device.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer(),
              let blit = commands.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width)
        // Small levels double as the glow around the letters.
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        self.texture = texture
        aspect = Float(width) / Float(height)
    }
}
