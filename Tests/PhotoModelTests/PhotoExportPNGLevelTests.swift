// PhotoExportPNGLevelTests.swift: a headless PNG export is written at deflate level 1 (level 6 was most of a
// scale-2 export's time, quality gate #5834) and stays lossless. On Linux the bytes are core's level-1 PNG; on
// macOS the system's zlib writes them (PhotoPNGWriteTests), smaller at 6 than at 1. Runs on Linux and macOS.
import CoreRaster
import Foundation
import PhotoModel
import SuiteKernel
import Testing

@Suite struct PhotoExportPNGLevelTests {
    @Test func aPNGExportIsLosslessAtLevelOne() throws {
        let (width, height) = (64, 48)
        var workspace = PhotoWorkspace()
        let bytes = PhotoBudgetTests.photoLike(width, height)
        try workspace.open(rgba8: bytes, width: width, height: height, name: "n.png")
        let data = try #require(try PhotoHeadless(workspace: workspace).export("png", options: .object([:])).first?.data)
        let decoded = try PhotoHeadless.codec.decode(data, longestSide: nil)
        #expect(decoded.rgba8 == bytes)
        let image = DecodedImage(rgba8: bytes, width: width, height: height)
        #expect(data == (try CoreRasterImageCodec(pngLevel: 1).encode(image, as: .png, quality: 1)))
        #expect(data != (try CoreRasterImageCodec(pngLevel: 6).encode(image, as: .png, quality: 1)))
    }
}
