import Metal
import UIKit

/// What a shared video carries on top of the ride: the map credits all the time, a small logo during
/// the ride, and a closing picture with name, distance and logo. Drawn once as pictures.
final class LightRideBranding: @unchecked Sendable {
    /// Required wherever the map data is shown.
    static let credits = "OpenFreeMap © OpenMapTiles Data from OpenStreetMap"
    static let address = "staza.world"
    /// All measures are for this size and scale with the video.
    static let canvas = CGSize(width: 1080, height: 1920)

    /// How visible each layer is at a clip time.
    struct Visibility: Equatable {
        var corner: Float
        var closing: Float
    }

    private let always: MTLTexture
    private let corner: MTLTexture
    private let closing: MTLTexture
    private let pipeline: MTLRenderPipelineState

    init?(title: String, highlight: String? = nil, distance: String?, size: CGSize, device: MTLDevice) {
        guard let logo = UIImage(named: "StazaLogo"),
              let library = try? device.makeLibrary(source: Self.shaders, options: nil),
              let always = Self.layer(size, device, draw: { Self.drawCredits() }),
              let corner = Self.layer(size, device, draw: { Self.drawCorner(logo) }),
              let closing = Self.layer(size, device, draw: { Self.drawClosing(logo, title: title, highlight: highlight, distance: distance) }) else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "brandingVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "brandingFragment")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = LightRideRenderer.outputFormat
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.pipeline = pipeline
        (self.always, self.corner, self.closing) = (always, corner, closing)
    }

    static func visibility(at time: Double, timeline: LightRideTimeline) -> Visibility {
        let closing = Float(LightRideTimeline.smootherstep((time - timeline.titleStart) / 0.8))
        return Visibility(corner: 1 - closing, closing: closing)
    }

    func encode(time: Double, timeline: LightRideTimeline, into output: MTLTexture, commands: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        let visibility = Self.visibility(at: time, timeline: timeline)
        for (texture, strength) in [(always, Float(1)), (corner, visibility.corner), (closing, visibility.closing)] where strength > 0.002 {
            var strength = strength
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentBytes(&strength, length: 4, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
    }

    // MARK: Pictures

    /// Draws in `canvas` units, from the top left.
    private static func layer(_ size: CGSize, _ device: MTLDevice, draw: () -> Void) -> MTLTexture? {
        let width = Int(size.width), height = Int(size.height), stride = width * 4
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: stride,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: size.width / canvas.width, y: -size.height / canvas.height)
        UIGraphicsPushContext(context)
        draw()
        UIGraphicsPopContext()
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LightRideRenderer.outputFormat, width: width, height: height, mipmapped: false)
        guard let data = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: stride)
        return texture
    }

    private static func drawCredits() {
        // Dark behind the words, or the bright route would swallow them.
        let colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.7).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 1]) {
            UIGraphicsGetCurrentContext()?.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 1_660), end: CGPoint(x: 0, y: 1_800), options: .drawsAfterEndLocation)
        }
        text(credits, font: .systemFont(ofSize: 30, weight: .medium), color: .white.withAlphaComponent(0.9), bottom: 1_850)
    }

    private static func drawCorner(_ logo: UIImage) {
        shadow()
        draw(logo, in: CGRect(x: 40, y: 84, width: 266, height: 112), alpha: 0.9)
    }

    private static func drawClosing(_ logo: UIImage, title: String, highlight: String?, distance: String?) {
        shadow()
        var bottom: CGFloat = 400
        if let distance {
            let font = UIFont.systemFont(ofSize: 84, weight: .semibold, width: .condensed)
            bottom -= text(distance, font: font, color: UIColor(red: 0xF5 / 255, green: 0xC8 / 255, blue: 0x23 / 255, alpha: 1), bottom: bottom) + 4
        }
        let light = UIColor(red: 0xED / 255, green: 0xE9 / 255, blue: 0xE2 / 255, alpha: 1)
        if let highlight { bottom -= text(highlight, font: .systemFont(ofSize: 44, weight: .semibold), color: light, bottom: bottom) + 10 }
        text(title, font: .systemFont(ofSize: 58, weight: .bold), color: light, bottom: bottom)
        draw(logo, in: CGRect(x: 320, y: 1_478, width: 440, height: 185), alpha: 1)
        text(address, font: .systemFont(ofSize: 40, weight: .medium), color: .white.withAlphaComponent(0.85), bottom: 1_724)
    }

    private static func shadow() {
        UIGraphicsGetCurrentContext()?.setShadow(offset: .zero, blur: 18, color: UIColor.black.withAlphaComponent(0.7).cgColor)
    }

    /// As large as fits into `frame`, in its middle.
    private static func draw(_ image: UIImage, in frame: CGRect, alpha: CGFloat) {
        let scale = min(frame.width / image.size.width, frame.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height), blendMode: .normal, alpha: alpha)
    }

    /// Centred, at most two lines, ending at `bottom`. Returns its height.
    @discardableResult
    private static func text(_ string: String, font: UIFont, color: UIColor, bottom: CGFloat) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine], width = canvas.width - 140
        let height = min(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: options, context: nil).height, font.lineHeight * 2).rounded(.up)
        text.draw(with: CGRect(x: 70, y: bottom - height, width: width, height: height + 1), options: options, context: nil)
        return height
    }

    private static let shaders = """
    #include <metal_stdlib>
    using namespace metal;
    struct BrandingOut { float4 position [[position]]; float2 place; };
    vertex BrandingOut brandingVertex(uint id [[vertex_id]]) {
        float2 corner = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1);
        return { float4(corner, 0, 1), float2(corner.x + 1, 1 - corner.y) / 2 };
    }
    fragment float4 brandingFragment(BrandingOut in [[stage_in]], texture2d<float> layer [[texture(0)]], constant float &strength [[buffer(0)]]) {
        constexpr sampler smooth(filter::linear);
        return layer.sample(smooth, in.place) * strength;
    }
    """
}
