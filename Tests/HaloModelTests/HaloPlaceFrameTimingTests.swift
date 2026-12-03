// HaloPlaceFrameTimingTests.swift: placed-images quality gate #6055, a 4000 × 3000 JPEG on a 1080p frame.
// `aStillPictureRendersTheSameFrameTwice` checks structure only, at a small size (the second render of an unchanged
// frame is the same pixels, one decode and one resample, on a private cache); `fourKJPEGFrameTiming` holds the p95 of the time the picture adds to a frame at
// 25 ms over 20 frames, wall-clock, so it runs from Tests/perf-suites.txt only. Linux and macOS.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import CoreRaster
import FlareCore
@testable import HaloModel
import SuiteKernel
import Testing

@Suite struct HaloPlaceFrameTimingTests {
    /// A `width` × `height` JPEG (4000 × 3000 unless given) covering a solid `frame` wide at 16:9, and the same solid
    /// without it.
    static func items(width: Int = 4000, height: Int = 3000, frame: Double = 1920) throws -> (placed: HaloDrawItem, plain: HaloDrawItem) {
        let photo = try JPEG.write(try PixelBuffer(width: width, height: height, fill: RGBA(r: 0.2, g: 0.4, b: 0.6, a: 1)))
        let asset = PlacedAsset(
            id: PlaceRules.assetID(of: photo), name: "photo-4000x3000.jpg", format: .jpeg,
            natural: Size(width: Double(width), height: Double(height)), data: photo)
        let item = HaloPlaceRenderTests.placed(asset, bounds: HaloLayerRect(x: 0, y: 0, width: frame, height: frame * 9 / 16))
        var plain = item
        plain.placedAsset = nil
        plain.placedImage = nil
        return (item, plain)
    }

    @Test func aStillPictureRendersTheSameFrameTwice() throws {
        // A private cache, so other suites drawing in parallel can't move the counts. PNG: core reads it on Linux too.
        let item = HaloPlaceRenderTests.placed(id: "still")
        let (asset, image) = (try #require(item.placedAsset), try #require(item.placedImage))
        var drawing = HaloPlacedDrawing()
        let first = try drawing.source(asset, image, matrix: item.matrix, width: 400, height: 400)
        let second = try drawing.source(asset, image, matrix: item.matrix, width: 400, height: 400)
        #expect(drawing.decodes == 1, "the second frame decoded the picture again")
        #expect(drawing.draws == 1, "the second frame resampled the picture again")
        #expect(first != nil && first == second)
    }

    @Test func aStillPictureClipsToItsOutlineOnce() throws {
        // The outline paint reads every picture pixel, so a still frame keeps the clipped picture, not just the source.
        let item = HaloPlaceRenderTests.placed(id: "clip")
        let (asset, image) = (try #require(item.placedAsset), try #require(item.placedImage))
        let outline = HaloOutline.rectangle(item.bounds)
        var drawing = HaloPlacedDrawing()
        var clips = 0
        for _ in 0..<2 {
            _ = try drawing.source(asset, image, matrix: item.matrix, width: 400, height: 400, outline: outline) {
                clips += 1
                return $0
            }
        }
        #expect(clips == 1, "the second frame clipped the picture to its outline again")
        // A different outline is a different picture.
        _ = try drawing.source(asset, image, matrix: item.matrix, width: 400, height: 400, outline: .ellipse(item.bounds)) {
            clips += 1
            return $0
        }
        #expect(clips == 2)
    }

    /// The packet's budget for a placed 4K picture: p95 ≤ 25 ms added per 1080p frame, on a release build.
    @Test(.disabled("waits on a Tests/perf-suites.txt line")) func fourKJPEGFrameTiming() throws {
        let (item, plain) = try Self.items()
        _ = try HaloPlaceRenderTests.render([item], width: 1920, height: 1080)  // the decode
        let clock = ContinuousClock()
        var added: [Double] = []
        for _ in 0..<20 {
            let base = try clock.measure { _ = try HaloPlaceRenderTests.render([plain], width: 1920, height: 1080) }
            let with = try clock.measure { _ = try HaloPlaceRenderTests.render([item], width: 1920, height: 1080) }
            let d = with - base
            added.append(Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15)
        }
        added.sort()
        let p95 = added[18]
        print("HALO-PLACED-4K added p50 \(added[9]) ms p95 \(p95) ms | budget 25 ms")
        #expect(p95 <= 25, "a 4K JPEG adds \(p95) ms to a 1080p frame (p95), over 25 ms")
        // A picture that moves every frame resamples every frame: measured, not gated here.
        var moving: [Double] = []
        for i in 0..<20 {
            var step = item
            step.matrix = .translation(x: Double(i) + 0.5, y: 0)
            let d = try clock.measure { _ = try HaloPlaceRenderTests.render([step], width: 1920, height: 1080) }
            moving.append(Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15)
        }
        moving.sort()
        print("HALO-PLACED-4K moving frame p50 \(moving[9]) ms p95 \(moving[18]) ms (whole frame)")
    }
}
