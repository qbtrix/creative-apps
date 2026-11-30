// Live/HaloDrawRules.swift: the one draw-list rule (#37), shared by
// LiveFrameDrawing and FakeFrameDrawing so the two can't drift apart, plus
// the draw list's summary and world boxes the viewer reads. Each item's
// style has its keyable numbers sampled at the frame (layer-styles HY-6).
// Each layer is placed through the layer it is, never by id: an id lookup
// scans every layer, so one per layer made huge's list quadratic (#5950).
// Linux-safe.
import FlareCore
import SuiteImaging

enum HaloDrawRules {
    /// Bottom first; nulls and out-of-span layers left out. A nil matrix or
    /// opacity from `placing` falls back to identity and `layer.opacity`.
    static func drawList(_ c: HaloComposition, at frame: Int, placing: any LayerPlacing) -> HaloDrawList {
        let items = c.layers.reversed().filter { $0.kind != .null && $0.isVisible(at: frame) }.map { layer in
            let matrix = placing.worldMatrix(of: layer, in: c, at: frame) ?? .identity
            return HaloDrawItem(
                layerID: layer.id, kind: layer.kind, bounds: layer.bounds(in: c), matrix: matrix,
                opacity: placing.value(.opacity, of: layer, in: c, at: frame) ?? layer.opacity,
                color: layer.color, blendMode: layer.blendMode, text: layer.text, gradient: layer.gradient,
                shape: layer.shape, stroke: HaloOutlines.stroke(of: layer, in: c, at: frame),
                placedAsset: layer.placedAsset(drawnThrough: matrix), placedImage: layer.placedImage(in: c),
                filters: layer.filters, style: style(of: layer, in: c, at: frame, placing: placing))
        }
        return HaloDrawList(width: c.width, height: c.height, frame: frame, items: items)
    }

    /// `layer`'s style with each shown style property at its value at `frame`
    /// (its track's, else the style's own); nil for an unstyled layer.
    static func style(of layer: HaloLayer, in c: HaloComposition, at frame: Int, placing: any LayerPlacing) -> LayerStyle? {
        guard layer.style != nil else { return nil }
        var sampled = layer
        for p in layer.styleProperties {
            if let v = placing.value(p, of: layer, in: c, at: frame) { sampled.setStyleValue(v, p) }
        }
        return sampled.style
    }
}

extension HaloDrawList {
    /// "3 layers drawn", "1 layer drawn", "No layers drawn": the canvas's value.
    public var drawnSummary: String {
        switch items.count {
        case 0: "No layers drawn"
        case 1: "1 layer drawn"
        default: "\(items.count) layers drawn"
        }
    }

    /// The axis-aligned box, in composition pixels, of the four corners of
    /// `layerID`'s bounds through its matrix; nil when it isn't drawn.
    public func worldBox(of layerID: String) -> HaloLayerRect? {
        guard let item = items.first(where: { $0.layerID == layerID }) else { return nil }
        let b = item.bounds
        let corners = [
            HaloPoint(x: b.x, y: b.y), HaloPoint(x: b.x + b.width, y: b.y),
            HaloPoint(x: b.x, y: b.y + b.height), HaloPoint(x: b.x + b.width, y: b.y + b.height),
        ].map { item.matrix.apply($0) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        return HaloLayerRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
