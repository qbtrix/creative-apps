// HaloPlace+Kernel.swift: Halo's project as the kernel's PlacedImageTarget (placed-images PH-1 stubs,
// PH-6 bodies): a solid keeps a PNG, JPEG or SVG picture in its own box; other kinds take none, so
// `placeFillBox` is nil there. The box the kernel sees is the solid as it shows (its transform box), so
// `place.read` and a fill agree with the viewer on a scaled solid. `placeSpecs` are the kernel's, with a fill's
// refusal and an unreadable file's in Halo's words; `placeNote` says what an SVG picture leaves out. A place adds a solid above the selection; a fill, replace, reset or focus
// changes the selected solid. Each is one step through `edit`, and a focus drag's token is its coalesce key.
// Linux-safe.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SuiteImaging
import SuiteKernel
import Synchronization

extension HaloProject: PlacedImageTarget {
    /// Why nothing can be placed: no composition; why the selected layer can't hold a picture.
    static let noPlaceComposition = "Make or open a composition to place into.",
        cantReadImage = "Can't read this image.",
        noPlaceLayer = "Select a solid layer first.",
        textTakesNoPicture = "A text layer can't hold a picture.",
        nullTakesNoPicture = "A null layer has nothing to fill.",
        shapeTakesNoPicture = "Only a solid layer can hold a picture."

    /// Why nothing can be placed now: no composition; nil when one is selected.
    public var placeHelp: String? { selectedComposition == nil ? Self.noPlaceComposition : nil }

    /// Why the selected layer can't take a picture: no composition, no layer, or not a solid; nil on a solid.
    var placeFillHelp: String? {
        if let placeHelp { return placeHelp }
        switch selectedLayer?.kind {
        case .solid: return nil
        case .text: return Self.textTakesNoPicture
        case .null: return Self.nullTakesNoPicture
        case .shape: return Self.shapeTakesNoPicture
        case nil: return Self.noPlaceLayer
        }
    }

    /// What a new picture fits inside: the composition's frame, or an empty rect with none.
    public var placeCanvas: Rect {
        guard let comp = selectedComposition else { return Rect(minX: 0, minY: 0, maxX: 0, maxY: 0) }
        return Rect(minX: 0, minY: 0, maxX: Double(comp.width), maxY: Double(comp.height))
    }

    /// The selected solid's box as it shows, which a fill covers: its rect at its sampled scale, where the
    /// transform box puts it (`transformSelection`), else its rect; nil for any other kind.
    public var placeFillBox: Rect? {
        guard let comp = selectedComposition, let layer = selectedLayer, layer.kind == .solid else { return nil }
        return transformSelection?.box ?? layer.fillBox(in: comp)
    }

    /// `box`, a shown box as `placeFillBox` gives it, as the selected solid's rect: its size over the layer's
    /// scale, about the rect's own centre (no place command moves a box's centre).
    func placeRect(_ box: Rect) -> HaloLayerRect {
        guard let comp = selectedComposition, let layer = selectedLayer, let shown = transformSelection?.box,
            shown.width > 0, shown.height > 0
        else { return box.layerRect }
        let b = layer.bounds(in: comp)
        let (w, h) = (box.width * b.width / shown.width, box.height * b.height / shown.height)
        return HaloLayerRect(x: b.x + (b.width - w) / 2, y: b.y + (b.height - h) / 2, width: w, height: h)
    }

    /// Every format the kernel places: PNG and JPEG raster, SVG through its PlacedVector.
    public var placeFormats: Set<PlacedFormat> { Set(PlacedFormat.allCases) }

    /// The selected solid's picture in its box, with its focus; nil when it shows none.
    public var placedSelection: (id: String, image: PlacedImage, asset: PlacedAsset)? {
        guard let box = placeFillBox, let layer = selectedLayer, let asset = layer.placedAsset else { return nil }
        return (layer.id, PlacedImage(assetID: asset.id, box: box, focus: layer.placedFocus), asset)
    }

    /// A PNG's or JPEG's pixel size from its header; the kernel sizes SVG itself.
    public func rasterSize(_ data: Data, format: PlacedFormat) throws -> Size {
        guard format != .svg else { throw CatalogError.unavailable(id: "place.image", why: PlaceRules.formatHelp) }
        guard let size = SuiteImaging.rasterSize(of: data) else { throw CatalogError.unavailable(id: "place.image", why: Self.cantReadImage) }
        return size
    }

    /// Adds a solid showing `asset` in `image.box` on top of the selected layer (else on top of all), spanning the
    /// composition, named after the file without its extension, and selects it: one step named `name`. The
    /// picture draws in place of the solid's colour, so the solid is clear around it.
    public mutating func insertPlaced(_ asset: PlacedAsset, _ image: PlacedImage, name: String) throws -> String {
        if let placeHelp { throw CatalogError.unavailable(id: "place.image", why: placeHelp) }
        var id = ""
        let added = edit(name, control: "halo.place") { doc in
            guard let c = doc.compositions.firstIndex(where: { $0.id == doc.selectedCompositionID }) else {
                throw HaloEditError.noComposition
            }
            let comp = doc.compositions[c]
            var layer = HaloLayer(
                id: doc.takeLayerID(in: comp.id), name: Self.placedLayerName(asset.name), kind: .solid, inFrame: 0,
                outFrame: comp.durationFrames, color: HaloLayerKind.solid.defaultColor, rect: image.box.layerRect)
            layer.placedAsset = asset
            layer.placedFocus = image.focus
            doc.compositions[c].layers.insert(layer, at: comp.layers.firstIndex { $0.id == doc.selectedLayerID } ?? 0)
            doc.selectedLayerID = layer.id
            id = layer.id
        }
        if !added { throw CatalogError.failed(id: "place.image", message: refusal?.message ?? Self.noPlaceComposition) }
        return id
    }

    /// Puts `image` (and `asset`, when given) into the selected solid: its box, picture and focus, one step named
    /// `name`; steps under one `drag` token fold into one. A text, null or shape layer refuses, changing nothing.
    public mutating func setPlaced(_ image: PlacedImage, asset: PlacedAsset?, name: String, drag: String?) throws {
        if let help = placeFillHelp { throw CatalogError.unavailable(id: "place", why: help) }
        let box = placeFillBox, rect = placeRect(image.box)
        let key = drag.flatMap { drag in selectedLayerID.map { CoalesceKey.key("place", on: [$0], drag: drag) } }
        let set = edit(name, control: "halo.place", coalesceKey: key) { doc in
            let (c, l) = try doc.selectedLayerIndices()
            if image.box != box { doc.compositions[c].layers[l].rect = rect }
            if let asset { doc.compositions[c].layers[l].placedAsset = asset }
            doc.compositions[c].layers[l].placedFocus = image.focus
        }
        if !set { throw CatalogError.failed(id: "place", message: refusal?.message ?? Self.noPlaceLayer) }
    }

    /// The kernel's five place specs, in Halo's words where the kernel's don't fit: `place.image` with `fill`
    /// refuses with why the selected layer can't hold a picture (`placeFillHelp`: a text layer, a null), not the
    /// kernel's frame wording; a file named .png, .jpg, .jpeg or .svg whose bytes aren't one says it can't be read,
    /// not which formats Place takes (`unreadable`).
    static var placeSpecs: [CommandSpec<HaloProject>] {
        PlaceCommands.specs(HaloProject.self).map { spec in
            guard spec.id == "place.image" || spec.id == "place.replace" else { return spec }
            return .typed(spec.id, title: spec.title, summary: spec.summary, kind: spec.kind, params: JSONValue.self,
                          schema: spec.params, result: spec.result, example: spec.example, availability: spec.availability) { p, json in
                guard case .object(let o) = json else { return try kernelPlace.run(spec.id, params: json, on: &p).result }
                if spec.id == "place.image", o["fill"] == .bool(true), let help = p.placeFillHelp {
                    throw CatalogError.unavailable(id: spec.id, why: help)
                }
                if case .string(let name)? = o["name"], case .string(let base64)? = o["base64"], unreadable(name: name, base64: base64) {
                    throw CatalogError.unavailable(id: spec.id, why: cantReadImage)
                }
                return try kernelPlace.run(spec.id, params: json, on: &p).result
            }
        }
    }

    /// Whether a file named like a format Place takes has bytes that sniff as none: a broken or mislabelled file.
    static func unreadable(name: String, base64: String) -> Bool {
        let ext = name.split(separator: ".").last.map { $0.lowercased() } ?? ""
        guard name.contains("."), (PlacedFormat.allCases.map(\.rawValue) + ["jpg"]).contains(ext), let data = Data(base64Encoded: base64),
            data.count <= PlaceRules.maxBytes
        else { return false }
        return PlaceRules.format(of: data) == nil
    }

    /// What Halo leaves out of an SVG picture: its strokes and text, which its render has no stroker for yet
    /// (the viewer draws without strokes to match); nil for a raster or an SVG of fills only.
    /// Parsed once per asset (`notes`), so an inspector body never re-reads the file.
    public static func placeNote(_ asset: PlacedAsset) -> String? {
        guard asset.format == .svg else { return nil }
        if let hit = notes.withLock({ $0[asset.id] }) { return hit }
        let vector = try? PlaceRules.vector(asset.data, name: asset.name)
        let strokes = vector?.items.contains { $0.strokeColor != nil && $0.strokeWidth > 0 } ?? false
        let text = vector?.skipped.contains { $0.hasPrefix("text") } ?? false
        let note = strokes || text ? strokesNotDrawn : nil
        notes.withLock { $0[asset.id] = .some(note) }
        return note
    }

    // ponytail: grows by one small entry per distinct SVG placed this run; evict if that ever matters.
    private static let notes = Mutex<[String: String?]>([:])

    /// The inspector's note under an SVG picture with strokes or text.
    public static let strokesNotDrawn = "Strokes aren't drawn yet: Halo shows this SVG's filled shapes only."

    /// The kernel's place specs as they are: what `placeSpecs` runs.
    static let kernelPlace = (try? CommandCatalog<HaloProject>(
        app: "halo", PlaceCommands.specs(HaloProject.self), history: { HaloCatalogSteps(project: $0) })) ?? .empty(app: "halo")

    /// "logo.png" places as "logo"; a name with nothing before its extension places as "Placed Image".
    static func placedLayerName(_ file: String) -> String {
        let stem = file.lastIndex(of: ".").map { String(file[..<$0]) } ?? file
        return stem.isEmpty ? "Placed Image" : stem
    }
}

extension Rect {
    /// This box as a solid's rect in composition pixels.
    var layerRect: HaloLayerRect { HaloLayerRect(x: minX, y: minY, width: width, height: height) }
}
