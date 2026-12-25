import simd
import SwiftUI

/// A look for the light ride. City, route and camera stay the same; a style only changes colours,
/// how buildings wake up, and the sky. New styles need no new geometry.
struct LightStyle: Identifiable, Equatable {
    /// Matches `EFFECT_…` in the shaders.
    enum Effect: Float {
        case windows = 0, neon, aurora, ember
    }

    let id: String
    let effect: Effect
    /// Window colours, linear RGB.
    let windowA: SIMD3<Float>
    let windowB: SIMD3<Float>
    let windowC: SIMD3<Float>
    let trail: SIMD3<Float>
    let road: SIMD3<Float>
    let haze: SIMD3<Float>
    let skyTop: SIMD3<Float>

    /// Staza gold: warm windows and street lamps.
    static let sodium = LightStyle(
        id: "sodium", effect: .windows,
        windowA: [1.0, 0.56, 0.20], windowB: [1.0, 0.74, 0.42], windowC: [0.55, 0.74, 1.0],
        trail: [1.0, 0.58, 0.05], road: [1.0, 0.45, 0.12], haze: [0.020, 0.022, 0.034], skyTop: [0.002, 0.003, 0.008])

    static let neon = LightStyle(
        id: "neon", effect: .neon,
        windowA: [1.0, 0.06, 0.55], windowB: [0.05, 0.75, 1.0], windowC: [0.48, 0.16, 1.0],
        trail: [0.10, 0.90, 1.0], road: [0.95, 0.08, 0.62], haze: [0.030, 0.010, 0.050], skyTop: [0.004, 0.001, 0.014])

    static let aurora = LightStyle(
        id: "aurora", effect: .aurora,
        windowA: [0.18, 1.0, 0.58], windowB: [0.55, 1.0, 0.82], windowC: [0.55, 0.38, 1.0],
        trail: [0.35, 1.0, 0.62], road: [0.10, 0.70, 0.62], haze: [0.008, 0.028, 0.036], skyTop: [0.001, 0.004, 0.012])

    static let ember = LightStyle(
        id: "ember", effect: .ember,
        windowA: [1.0, 0.20, 0.03], windowB: [1.0, 0.42, 0.08], windowC: [1.0, 0.10, 0.04],
        trail: [1.0, 0.34, 0.06], road: [1.0, 0.16, 0.03], haze: [0.030, 0.010, 0.008], skyTop: [0.007, 0.002, 0.003])

    static let all = [sodium, neon, aurora, ember]

    /// The style with an id from the server; gold for one this app does not know.
    static func named(_ id: String) -> LightStyle { all.first { $0.id == id } ?? sodium }

    static func color(_ value: SIMD3<Float>) -> Color {
        Color(.sRGBLinear, red: Double(value.x), green: Double(value.y), blue: Double(value.z))
    }

    /// The dark ground of a picture in this style, far away from the light.
    var night: Color { Self.color(haze * 0.18) }
}
