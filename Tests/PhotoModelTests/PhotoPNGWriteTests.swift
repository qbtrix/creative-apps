// PhotoPNGWriteTests.swift (quality gate #5833): the PNG `CoreRasterImageCodec` writes for every saved layer,
// merged image and export. Its rows are the image's own straight 8-bit values, so a translucent pixel at any alpha
// reads back unchanged, and core's PNG reader takes the file. On macOS a picture taller than one band is deflated
// in several, joined into one stream (quality gate #5834): it reads back whole through both readers. The save-time budget for a 3000 x 2000 layer lives
// in PhotoPNGWriteBudgetTests (Tests/perf-suites.txt). Runs on Linux and macOS.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import CoreRaster
import PhotoModel
import Testing

@Suite struct PhotoPNGWriteTests {
    /// 256 x 4: every alpha 0...255 across a row, colour channels varying with it.
    static let everyAlpha: DecodedImage = {
        var out = [UInt8]()
        for y in 0..<4 { for a in 0..<256 { out += [UInt8(a), UInt8(255 - a), UInt8((a * 7 + y) & 255), UInt8(a)] } }
        return DecodedImage(rgba8: out, width: 256, height: 4)
    }()

    @Test func everyStraightPixelReadsBackAsWritten() throws {
        let codec = CoreRasterImageCodec()
        let png = try codec.encode(Self.everyAlpha, as: .png, quality: 1)
        let back = try codec.decode(png, longestSide: nil)
        #expect(back.width == 256 && back.height == 4)
        // Alpha 0 carries no colour; every other pixel comes back byte for byte.
        let image = Self.everyAlpha.rgba8, read = back.rgba8
        let wrong = stride(from: 0, to: image.count, by: 4).filter { i in
            image[i + 3] > 0 && image[i..<(i + 4)] != read[i..<(i + 4)]
        }
        #expect(wrong.isEmpty, "\(wrong.count) pixels changed, first at byte \(wrong.first ?? -1)")
    }

    @Test func coreReadsTheFile() throws {
        let png = try CoreRasterImageCodec().encode(Self.everyAlpha, as: .png, quality: 1)
        let buffer = try PNG.read(png)
        #expect(buffer.width == 256 && buffer.height == 4)
    }

    /// 1200 x 1000 is two bands on macOS (`CoreRasterImageCodec.bandBytes`); the second starts mid-picture.
    @Test(arguments: [1, 6]) func aPictureOfSeveralBandsReadsBackWhole(level: Int) throws {
        let (width, height) = (1200, 1000)
        #expect(height * (width * 4 + 1) > CoreRasterImageCodec.bandBytes)
        let bytes = PhotoBudgetTests.photoLike(width, height)
        let codec = CoreRasterImageCodec(pngLevel: level)
        let png = try codec.encode(DecodedImage(rgba8: bytes, width: width, height: height), as: .png, quality: 1)
        #expect(try PNG.read(png).rgba8() == bytes)
        #expect(try codec.decode(png, longestSide: nil).rgba8 == bytes)
        // An export hands the encoder core's buffer; it writes the same file.
        #expect(try codec.encode(buffer: PixelBuffer(rgba8: bytes, width: width, height: height), as: .png, quality: 1) == png)
    }
}
