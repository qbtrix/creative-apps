// PhotoPNGProfileTests.swift (quality gate #5833): a PNG that carries an ICC profile (an iCCP chunk, as a phone's
// Display P3 export does) is colour matched to sRGB on macOS, the same as a HEIC or TIFF of that picture, instead of
// being read as stored. An untagged PNG still reads exactly as stored. macOS only: Linux has no colour management.
#if canImport(CoreGraphics)
import CoreGraphics
import CoreRaster
import Foundation
import PhotoModel
import Testing

@Suite struct PhotoPNGProfileTests {
    /// The audit's pixel: what a Display P3 photo held at the spot it sampled.
    static let p3Pixel: [UInt8] = [246, 122, 96, 255]

    static func untagged() throws -> Data {
        let rgba = (0..<(8 * 8)).flatMap { _ in p3Pixel }
        return try CoreRasterImageCodec().encode(DecodedImage(rgba8: rgba, width: 8, height: 8), as: .png, quality: 1)
    }

    /// `png` with an iCCP chunk holding `profile` right after IHDR, where the PNG spec puts it.
    static func tagged(_ png: Data, profile: Data) -> Data {
        var bytes = [UInt8](png)
        let body = Array("ICC".utf8) + [0, 0] + [UInt8](Deflate.zlib(profile))
        let typed = Array("iCCP".utf8) + body
        let crc = typed.reduce(UInt32.max) { c, byte in
            (0..<8).reduce(c ^ UInt32(byte)) { r, _ in r & 1 == 1 ? 0xEDB8_8320 ^ (r >> 1) : r >> 1 }
        } ^ UInt32.max
        func be(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (24 - 8 * $0)) } }
        bytes.insert(contentsOf: be(UInt32(body.count)) + typed + be(crc), at: 33)
        return Data(bytes)
    }

    @Test func aDisplayP3PNGIsColourMatchedToSRGB() throws {
        let profile = try #require(CGColorSpace(name: CGColorSpace.displayP3)?.copyICCData() as Data?)
        let image = try CoreRasterImageCodec().decode(Self.tagged(try Self.untagged(), profile: profile), longestSide: nil)
        let pixel = Array(image.rgba8.prefix(4))
        // P3's red is outside sRGB, so the matched pixel is redder and less green and blue than the stored values.
        #expect(pixel[0] > Self.p3Pixel[0] && pixel[1] < Self.p3Pixel[1] && pixel[2] < Self.p3Pixel[2],
                "a Display P3 PNG read as \(pixel), the stored \(Self.p3Pixel)")
    }

    @Test func anUntaggedPNGReadsAsStored() throws {
        let image = try CoreRasterImageCodec().decode(try Self.untagged(), longestSide: nil)
        #expect(Array(image.rgba8.prefix(4)) == Self.p3Pixel)
    }
}
#endif
