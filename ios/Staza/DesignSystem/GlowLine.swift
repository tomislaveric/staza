import SwiftUI

/// The colours of a glowing line, from the outside in.
struct GlowColors: Equatable {
    let halo: Color
    let line: Color
    let core: Color

    /// Staza itself.
    static let brand = GlowColors(halo: StazaColor.glow, line: StazaColor.accent, core: StazaColor.core)

    init(halo: Color, line: Color, core: Color) { (self.halo, self.line, self.core) = (halo, line, core) }

    /// As in the video of this style.
    init(_ style: LightStyle) {
        if style == .sodium {
            self = .brand
        } else {
            let color = LightStyle.color(style.trail)
            self.init(halo: color, line: color, core: LightStyle.color(style.trail * 0.35 + 0.65))
        }
    }
}

/// A line of light: halo, colour and bright core. Drawn once, it does not pulse.
struct GlowLine: View {
    let colors: GlowColors
    /// Width of the coloured line; the halo is a few times as wide.
    var width: CGFloat = 3
    /// Share of the full halo. Small pictures need less to stay sharp.
    var halo: Double = 1
    /// Away from the main thread, for lists.
    var isAsynchronous = false
    let path: (CGSize) -> Path

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: isAsynchronous) { context, size in
            let path = path(size)
            func stroke(_ color: Color, _ share: CGFloat, blur: CGFloat, opacity: Double) {
                context.drawLayer { layer in
                    if blur > 0 { layer.addFilter(.blur(radius: width * blur)) }
                    layer.opacity = opacity
                    layer.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width * share, lineCap: .round, lineJoin: .round))
                }
            }
            stroke(colors.halo, 4, blur: 2.4, opacity: 0.45 * halo)
            stroke(colors.halo, 1.8, blur: 0.7, opacity: 0.7 * halo)
            stroke(colors.line, 1, blur: 0, opacity: 1)
            stroke(colors.core, 0.45, blur: 0.08, opacity: 1)
        }
        .accessibilityHidden(true)
    }
}
