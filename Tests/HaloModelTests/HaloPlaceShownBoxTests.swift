// HaloPlaceShownBoxTests.swift: placed-images quality gate #6055, the Model half. A fill into a solid that
// transform.set resized covers the box the solid shows, keeps the picture's aspect in the draw list, and
// place.read reports that box. A fill on a text layer refuses in Halo's words, a broken file named .png says
// it can't be read, and an SVG with strokes or text gets the inspector's "Strokes aren't drawn yet" note.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
@testable import HaloModel
import SuiteKernel
import Testing

@Suite struct HaloPlaceShownBoxTests {
    /// The 1920 × 1080 Background solid, shown at 800 × 300 centred on (600, 290).
    static func resizedBackground() throws -> HaloProject {
        var project = try HaloPlaceTests.project(select: "Background")
        let shown = Rect(minX: 200, minY: 140, maxX: 1000, maxY: 440)
        try project.setTransform(TransformBox(box: shown, degrees: 0, flipX: false, flipY: false), name: "Scale", drag: nil)
        #expect(project.transformSelection?.box.width ?? 0 == 800)
        return project
    }

    @Test func aFillCoversTheBoxTheResizedSolidShows() throws {
        var project = try Self.resizedBackground()
        let shown = try #require(project.transformSelection?.box)
        _ = try HaloProject.catalog.run("place.image", params: HaloPlaceTests.place(true), on: &project)
        let read = try HaloProject.catalog.run("place.read", params: .object([:]), on: &project).result
        guard case .object(let o) = read, case .object(let box)? = o["box"] else { Issue.record("no box in \(read)"); return }
        #expect(box["minX"] == .number(shown.minX) && box["maxX"] == .number(shown.maxX), "place.read box \(box)")
        #expect(box["minY"] == .number(shown.minY) && box["maxY"] == .number(shown.maxY), "place.read box \(box)")
        #expect(project.transformSelection?.box == shown, "the fill moved or resized the solid")
    }

    @Test func theDrawListKeepsThePicturesAspectOnAResizedSolid() throws {
        var project = try Self.resizedBackground()
        _ = try HaloProject.catalog.run("place.image", params: HaloPlaceTests.place(true), on: &project)
        let item = try #require(project.viewerDrawList?.items.first { $0.placedAsset != nil })
        let asset = try #require(item.placedAsset)
        let b = item.bounds
        let local = Rect(minX: b.x, minY: b.y, maxX: b.x + b.width, maxY: b.y + b.height)
        let drawn = PlaceRules.drawnRect(PlacedImage(assetID: asset.id, box: local), natural: asset.natural)
        let m = item.matrix
        let (kx, ky) = ((m.a * m.a + m.b * m.b).squareRoot(), (m.c * m.c + m.d * m.d).squareRoot())
        let aspect = drawn.width * kx / (drawn.height * ky)
        #expect(abs(aspect - 2) < 1e-6, "the 2:1 logo shows at \(aspect):1 on the resized solid")
    }

    @Test func aResetOnAResizedSolidGivesTheShownBoxThePicturesAspect() throws {
        var project = try Self.resizedBackground()
        _ = try HaloProject.catalog.run("place.image", params: HaloPlaceTests.place(true), on: &project)
        let reset = PlaceIntent.resetSize.command
        _ = try HaloProject.catalog.run(reset.id, params: reset.params, on: &project)
        let shown = try #require(project.transformSelection?.box)
        #expect(abs(shown.width - 800) < 1e-6 && abs(shown.height - 400) < 1e-6, "reset gave \(shown)")
    }

    @Test func aFillOnATextLayerRefusesInHalosWords() throws {
        var project = try HaloPlaceTests.project(select: "Title")
        #expect(throws: CatalogError.unavailable(id: "place.image", why: HaloProject.textTakesNoPicture)) {
            try HaloProject.catalog.run("place.image", params: HaloPlaceTests.place(true), on: &project)
        }
    }

    @Test func aBrokenFileNamedLikeAnImageSaysItCantBeRead() throws {
        var project = try HaloPlaceTests.project(select: "Badge")
        let junk = Data("not a picture".utf8).base64EncodedString()
        let before = project.document
        #expect(throws: CatalogError.unavailable(id: "place.image", why: HaloProject.cantReadImage)) {
            try HaloProject.catalog.run("place.image", params: .object(["name": .string("broken.png"), "base64": .string(junk)]), on: &project)
        }
        #expect(throws: CatalogError.unavailable(id: "place.image", why: PlaceRules.formatHelp)) {
            try HaloProject.catalog.run("place.image", params: .object(["name": .string("notes.txt"), "base64": .string(junk)]), on: &project)
        }
        #expect(project.document == before)
    }

    @Test func anSVGWithStrokesOrTextGetsTheNote() {
        func svg(_ body: String) -> PlacedAsset {
            let data = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">\#(body)</svg>"#.utf8)
            return PlacedAsset(id: PlaceRules.assetID(of: data), name: "logo.svg", format: .svg, natural: Size(width: 100, height: 50), data: data)
        }
        let filled = svg(##"<rect width="100" height="50" fill="#f00"/>"##)
        let stroked = svg(##"<path d="M0 0 L100 50" stroke="#000" stroke-width="4" fill="none"/>"##)
        let text = svg(##"<rect width="10" height="10" fill="#f00"/><text x="0" y="40">Hi</text>"##)
        #expect(HaloProject.placeNote(filled) == nil)
        #expect(HaloProject.placeNote(stroked) == HaloProject.strokesNotDrawn)
        #expect(HaloProject.placeNote(text) == HaloProject.strokesNotDrawn)
        #expect(HaloProject.placeNote(HaloPlaceTests.asset) == nil)
    }
}
