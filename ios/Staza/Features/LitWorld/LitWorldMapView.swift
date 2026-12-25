import MapLibre
import SwiftUI

/// The dark map under the light: only enough of water, main roads and names to find one's way.
enum LitWorldStyle {
    private static func color(_ red: Double, _ green: Double, _ blue: Double) -> UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }
    static let night = color(0.022, 0.025, 0.037)

    /// Without layers; everything is added in `dress`, so provider and fonts are all it needs.
    static func json(vectorURL: String, glyphs: String) throws -> URL {
        let style: [String: Any] = ["version": 8, "glyphs": glyphs, "sources": ["map": ["type": "vector", "url": vectorURL]],
                                    "layers": [["id": "night", "type": "background", "paint": ["background-color": "#060609"]]]]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lit-world-style.json")
        try JSONSerialization.data(withJSONObject: style).write(to: file)
        return file
    }

    static func dress(_ style: MLNStyle, tiles: String) {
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
        roads.lineWidth = CollectibleMapIcons.zoomStops([6: 0.5, 12: 1, 16: 3], scale: 1)
        style.addLayer(roads)

        let source = MLNRasterTileSource(identifier: "lit", tileURLTemplates: [tiles], options: [
            .tileSize: LitWorldFrame.tilePoints, .minimumZoomLevel: LitWorldTiles.zooms.lowerBound, .maximumZoomLevel: LitWorldTiles.zooms.upperBound,
        ])
        style.addSource(source)
        let light = MLNRasterStyleLayer(identifier: "lit", source: source)
        light.rasterFadeDuration = NSExpression(forConstantValue: 250)
        style.addLayer(light)

        for (kinds, size, zoom, strength) in [(["city"], 13.0, 4.0, 0.62), (["town"], 11.5, 9, 0.5), (["village", "suburb"], 10.5, 11.5, 0.42)] {
            let names = MLNSymbolStyleLayer(identifier: "names-\(kinds[0])", source: map)
            names.sourceLayerIdentifier = "place"
            names.predicate = NSPredicate(format: "class IN %@", kinds)
            names.minimumZoomLevel = Float(zoom)
            names.maximumZoomLevel = 15
            names.text = NSExpression(forKeyPath: "name")
            names.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
            names.textFontSize = NSExpression(forConstantValue: size)
            names.textColor = NSExpression(forConstantValue: UIColor(white: 1, alpha: strength))
            names.textHaloColor = NSExpression(forConstantValue: night.withAlphaComponent(0.85))
            names.textHaloWidth = NSExpression(forConstantValue: 0.8)
            style.addLayer(names)
        }
    }
}

struct LitWorldMapView: UIViewRepresentable {
    let style: URL
    let tiles: String
    let center: CLLocationCoordinate2D
    let zoom: Double

    func makeCoordinator() -> Coordinator { Coordinator(tiles: tiles) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: style)
        map.delegate = context.coordinator
        map.backgroundColor = LitWorldStyle.night
        map.minimumZoomLevel = 4
        map.maximumZoomLevel = 17
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.logoView.isHidden = true
        map.attributionButton.isHidden = true
        map.setCenter(center, zoomLevel: zoom, animated: false)
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {}

    final class Coordinator: NSObject, MLNMapViewDelegate {
        private let tiles: String
        init(tiles: String) { self.tiles = tiles }
        func mapView(_ map: MLNMapView, didFinishLoading style: MLNStyle) { LitWorldStyle.dress(style, tiles: tiles) }
    }
}
