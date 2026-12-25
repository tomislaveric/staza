import MapLibre
import SwiftUI

/// The dark map under the light: only enough of water, main roads and names to find one's way.
enum LitWorldStyle {
    private static func color(_ red: Double, _ green: Double, _ blue: Double) -> UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }
    static let night = color(0.022, 0.025, 0.037)
    private static let fallbackFont = "Noto Sans Regular"

    /// A style with the provider's map data and nothing in it; `dress` adds what is shown. Fonts come
    /// from the served style, so the provider stays a server setting.
    static func file(template: String, served: Data) throws -> URL {
        let known = try JSONSerialization.jsonObject(with: served) as? [String: Any]
        var style: [String: Any] = [
            "version": 8, "sources": ["map": ["type": "vector", "tiles": [template], "maxzoom": 14]],
            "layers": [["id": "night", "type": "background", "paint": ["background-color": "#060609"]]],
            "metadata": ["font": font(known)],
        ]
        style["glyphs"] = known?["glyphs"]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lit-world-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: style).write(to: file)
        return file
    }

    /// The font the provider uses for places.
    static func font(_ style: [String: Any]?) -> String {
        for layer in style?["layers"] as? [[String: Any]] ?? [] where layer["source-layer"] as? String == "place" {
            if let fonts = (layer["layout"] as? [String: Any])?["text-font"] as? [String], let font = fonts.first { return font }
        }
        return fallbackFont
    }

    static func font(in file: URL) -> String {
        let style = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return (style?["metadata"] as? [String: String])?["font"] ?? fallbackFont
    }

    static func dress(_ style: MLNStyle, font: String, tiles: String) {
        guard let map = style.source(withIdentifier: "map") else { return }
        (style.layer(withIdentifier: "night") as? MLNBackgroundStyleLayer)?.backgroundColor = NSExpression(forConstantValue: night)

        let water = MLNFillStyleLayer(identifier: "water", source: map)
        water.sourceLayerIdentifier = "water"
        water.fillColor = NSExpression(forConstantValue: color(0.034, 0.042, 0.066))
        style.addLayer(water)

        let roads = MLNLineStyleLayer(identifier: "roads", source: map)
        roads.sourceLayerIdentifier = "transportation"
        roads.predicate = NSPredicate(format: "class IN {'motorway', 'trunk', 'primary', 'secondary'}")
        roads.lineColor = NSExpression(forConstantValue: color(0.085, 0.092, 0.118))
        roads.lineWidth = LitWorldStyle.zoomStops([6: 0.5, 12: 1, 16: 3])
        style.addLayer(roads)

        for (kinds, size, zoom, strength) in [(["city"], 13.0, 4.0, 0.62), (["town"], 11.5, 9, 0.5), (["village", "suburb"], 10.5, 11.5, 0.42)] {
            let names = MLNSymbolStyleLayer(identifier: "names-\(kinds[0])", source: map)
            names.sourceLayerIdentifier = "place"
            names.predicate = NSPredicate(format: "class IN %@", kinds)
            names.minimumZoomLevel = Float(zoom)
            names.maximumZoomLevel = 15
            names.text = NSExpression(forKeyPath: "name")
            names.textFontNames = NSExpression(forConstantValue: [font])
            names.textFontSize = NSExpression(forConstantValue: size)
            names.textColor = NSExpression(forConstantValue: UIColor(white: 1, alpha: strength))
            names.textHaloColor = NSExpression(forConstantValue: night.withAlphaComponent(0.85))
            names.textHaloWidth = NSExpression(forConstantValue: 0.8)
            style.addLayer(names)
        }
        light(style, tiles: tiles)
    }

    private static func zoomStops(_ stops: [Double: Double]) -> NSExpression {
        NSExpression(
            format: "mgl_interpolate:withCurveType:parameters:stops:($zoomLevel, 'linear', nil, %@)",
            stops.reduce(into: [NSNumber: NSNumber]()) { $0[NSNumber(value: $1.key)] = NSNumber(value: $1.value) }
        )
    }

    /// Puts the light between the dark map and its names, in place of an earlier one.
    static func light(_ style: MLNStyle, tiles: String) {
        if let old = style.layer(withIdentifier: "lit") { style.removeLayer(old) }
        if let old = style.source(withIdentifier: "lit") { style.removeSource(old) }
        let source = MLNRasterTileSource(identifier: "lit", tileURLTemplates: [tiles], options: [
            .tileSize: LitWorldFrame.tilePoints, .minimumZoomLevel: LitWorldTiles.zooms.lowerBound, .maximumZoomLevel: LitWorldTiles.zooms.upperBound,
        ])
        style.addSource(source)
        let light = MLNRasterStyleLayer(identifier: "lit", source: source)
        light.rasterFadeDuration = NSExpression(forConstantValue: UIAccessibility.isReduceMotionEnabled ? 0 : 250)
        if let names = style.layer(withIdentifier: "names-city") { style.insertLayer(light, below: names) } else { style.addLayer(light) }
    }
}

struct LitWorldMapView: UIViewRepresentable {
    let content: LitWorldModel.Content

    func makeCoordinator() -> Coordinator { Coordinator(content) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: UIScreen.main.bounds, styleURL: content.style)
        map.delegate = context.coordinator
        map.backgroundColor = LitWorldStyle.night
        map.minimumZoomLevel = 4
        map.maximumZoomLevel = Double(LitWorldTiles.zooms.upperBound)
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        // The credits are always readable on the screen itself.
        map.logoView.isHidden = true
        map.attributionButton.isHidden = true
        Self.look(map, at: content.focus)
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        let coordinator = context.coordinator, old = coordinator.content
        coordinator.content = content
        if old.tiles != content.tiles, coordinator.isDressed, let style = map.style { LitWorldStyle.light(style, tiles: content.tiles) }
        // Stays where the player moved it, until there is another ride to look at.
        if old.focus.activity != content.focus.activity { Self.look(map, at: content.focus) }
    }

    private static func look(_ map: MLNMapView, at focus: LitWorldModel.Focus) {
        let bounds = MLNCoordinateBounds(sw: .init(latitude: focus.south, longitude: focus.west), ne: .init(latitude: focus.north, longitude: focus.east))
        map.setVisibleCoordinateBounds(bounds, edgePadding: UIEdgeInsets(top: 110, left: 36, bottom: 150, right: 36), animated: false, completionHandler: nil)
        // A very short ride would fill the screen with one house.
        if map.zoomLevel > 14.5 { map.setZoomLevel(14.5, animated: false) }
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var content: LitWorldModel.Content
        private(set) var isDressed = false

        init(_ content: LitWorldModel.Content) { self.content = content }

        func mapView(_ map: MLNMapView, didFinishLoading style: MLNStyle) {
            isDressed = true
            LitWorldStyle.dress(style, font: LitWorldStyle.font(in: content.style), tiles: content.tiles)
        }
    }
}
