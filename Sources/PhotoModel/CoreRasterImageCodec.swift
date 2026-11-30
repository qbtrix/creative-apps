// CoreRasterImageCodec.swift (adopt-command-catalog AC-p2): PhotoImageCodec over creative-core's PNG and JPEG
// codecs, for the headless document and Linux. Pixels cross as CoreRaster's premultiplied linear PixelBuffer, as
// core's codecs take them. Until core's PNG lands (IC-4/IC-5 at the pinned commit) a PNG falls back to the small
// reader and writer here (W3C PNG: 8-bit RGB or RGBA, no interlace, the five filters; zlib through core's
// Deflate and Inflate); JPEG refuses with core's reason until IC-jpeg. On macOS a PNG is read first by SuiteImaging's
// SystemImageDecoder as stored (the same 8-bit values, scaled on the GPU), because the Swift reader takes seconds
// on a camera-size layer (quality gate #5833). A PNG with an ICC profile (a Display P3 export) and any other file
// (HEIC, TIFF, a PSD's composite) go there colour matched to sRGB, so one picture lands the same in any container.
// On Darwin a PNG is written from the image's own straight rows, deflated by the system's zlib (the Swift Deflate
// took seconds per layer on a 3000 x 2000 save).
// On Linux that decoder reads nothing; `readExtensions` says which this platform reads. Linux-safe.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
#if canImport(Darwin)
import Foundation // NSData's system zlib, for the PNG writer
#endif
import CoreRaster
import SuiteImaging
import SuiteModel

/// PNG and JPEG through CoreRaster; HEIC, TIFF and PSD through the system on macOS.
public struct CoreRasterImageCodec: PhotoImageCodec {
    /// Core's deflate level for PNG writes. Saves keep 6, so a saved file stays byte for byte; exports pass 1.
    public let pngLevel: Int
    public init(pngLevel: Int = 6) { self.pngLevel = pngLevel }

    /// The files CoreRaster reads itself.
    static let rasterExtensions = SuiteImageFormat.png.extensions
        + SuiteImageFormat.jpeg.extensions

    public var readExtensions: Set<String> { Set(Self.rasterExtensions).union(SystemImageDecoder.extensions) }

    public func decode(_ data: Data, longestSide: Int?) throws -> DecodedImage {
        // A PNG with an ICC profile (a phone's Display P3 export) is colour matched like a HEIC; one without is sRGB.
        let stored = data.starts(with: Self.signature) && !Self.hasProfile(data)
        if !data.starts(with: [0xFF, 0xD8, 0xFF]),
           let image = SystemImageDecoder.decode(data, longestSide: longestSide, asStored: stored) {
            return DecodedImage(rgba8: image.rgba8, width: image.width, height: image.height)
        }
        var buffer = try Self.read(data)
        let longest = max(buffer.width, buffer.height)
        if let side = longestSide, side > 0, longest > side {
            let scale = Double(side) / Double(longest)
            buffer = try buffer.resized(width: max(Int((Double(buffer.width) * scale).rounded()), 1),
                                        height: max(Int((Double(buffer.height) * scale).rounded()), 1), filter: .bilinear)
        }
        return DecodedImage(rgba8: try buffer.rgba8(), width: buffer.width, height: buffer.height)
    }

    public func encode(_ image: DecodedImage, as format: ImageFormat, quality: Double) throws -> Data {
        if format == .png, let png = Self.systemPNG(image) { return png }
        return try encode(buffer: PixelBuffer(rgba8: image.rgba8, width: image.width, height: image.height), as: format, quality: quality)
    }

    /// `buffer` as `format`, straight to core's encoder: no 8-bit round trip on the way in.
    public func encode(buffer: PixelBuffer, as format: ImageFormat, quality: Double) throws -> Data {
        switch format {
        case .jpeg: return try JPEG.write(buffer, quality: Int((min(max(quality, 0), 1) * 100).rounded()))
        case .png:
            do { return try PNG.write(buffer, level: pngLevel) } catch CodecError.unsupported { return try Self.writePNG(buffer) }
        }
    }

    static let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]

    /// Whether the PNG `data` has an iCCP chunk before its image data (where the PNG spec puts it).
    static func hasProfile(_ data: Data) -> Bool {
        let b = [UInt8](data.prefix(1 << 20))
        var at = 8
        while at + 8 <= b.count {
            let length = b[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) }, type = b[(at + 4)..<(at + 8)]
            if type.elementsEqual("iCCP".utf8) { return true }
            if type.elementsEqual("IDAT".utf8) || length < 0 { return false }
            at += 12 + length
        }
        return false
    }

    /// `data` as a premultiplied linear buffer: core's PNG, then this file's, for a PNG; core's JPEG otherwise.
    static func read(_ data: Data) throws -> PixelBuffer {
        guard data.starts(with: signature) else { return try JPEG.read(data) }
        do { return try PNG.read(data) } catch CodecError.unsupported { return try readPNG(data) }
    }

    /// `buffer` as an 8-bit RGBA PNG: straight sRGB rows, filter 0, one IDAT.
    static func writePNG(_ buffer: PixelBuffer) throws -> Data {
        let rgba = try buffer.rgba8(), stride = buffer.width * 4
        var raw = [UInt8](), out = signature
        raw.reserveCapacity(buffer.height * (stride + 1))
        for y in 0..<buffer.height { raw.append(0); raw += rgba[(y * stride)..<((y + 1) * stride)] }
        func chunk(_ type: String, _ body: [UInt8]) {
            let typed = Array(type.utf8) + body
            out += bigEndian(body.count) + typed + bigEndian(Int(crc32(typed)))
        }
        chunk("IHDR", bigEndian(buffer.width) + bigEndian(buffer.height) + [8, 6, 0, 0, 0])
        chunk("IDAT", [UInt8](Deflate.zlib(Data(raw))))
        chunk("IEND", [])
        return Data(out)
    }

    /// `image`'s own straight 8-bit rows as an RGBA PNG (filter 0, one IDAT), deflated by the system's zlib
    /// (Foundation, level 5), many times faster than the Swift Deflate on a camera-size layer; nil off Darwin or when
    /// the system can't compress, so the caller writes it in Swift.
    static func systemPNG(_ image: DecodedImage) -> Data? {
        #if canImport(Darwin)
        let stride = image.width * 4
        guard image.width > 0, image.height > 0, image.width <= PNG.maxSide, image.height <= PNG.maxSide,
              image.rgba8.count == stride * image.height else { return nil }
        var raw = Data(capacity: image.height * (stride + 1))
        for y in 0..<image.height {
            raw.append(0)
            raw.append(contentsOf: image.rgba8[(y * stride)..<((y + 1) * stride)])
        }
        guard let deflated = try? (raw as NSData).compressed(using: .zlib) as Data else { return nil }
        // zlib's wrapper (RFC 1950): CMF/FLG for a 32 KiB window at the default level, then Adler-32.
        var stream = Data([0x78, 0x9C])
        stream.append(deflated)
        stream.append(contentsOf: bigEndian(Int(adler32(raw))))
        var out = Data(signature)
        func chunk(_ type: String, _ body: Data) {
            var typed = Data(type.utf8)
            typed.append(body)
            out.append(contentsOf: bigEndian(body.count))
            out.append(typed)
            out.append(contentsOf: bigEndian(Int(crc32(typed))))
        }
        chunk("IHDR", Data(bigEndian(image.width) + bigEndian(image.height) + [8, 6, 0, 0, 0]))
        chunk("IDAT", stream)
        chunk("IEND", Data())
        return out
        #else
        return nil
        #endif
    }

    /// The Adler-32 of `data` (RFC 1950), summed in blocks short enough that neither sum overflows.
    static func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var at = 0
            while at < bytes.count {
                let end = min(at + 5552, bytes.count)
                for i in at..<end { a &+= UInt32(bytes[i]); b &+= a }
                (a, b, at) = (a % 65521, b % 65521, end)
            }
        }
        return b << 16 | a
    }

    /// An 8-bit RGB or RGBA, non-interlaced PNG; `CodecError` for anything else or a broken file.
    static func readPNG(_ data: Data) throws -> PixelBuffer {
        let b = [UInt8](data)
        func be(_ at: Int) -> Int { b[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) } }
        var at = 8, idat = [UInt8](), width = 0, height = 0, channels = 0
        while at + 12 <= b.count {
            let length = be(at), type = String(decoding: b[(at + 4)..<(at + 8)], as: UTF8.self)
            guard length >= 0, at + 12 + length <= b.count else { throw CodecError.damaged("a chunk runs past the end") }
            if type == "IHDR", length == 13 {
                (width, height) = (be(at + 8), be(at + 12))
                let form = Array(b[(at + 16)..<(at + 21)])
                guard form == [8, 6, 0, 0, 0] || form == [8, 2, 0, 0, 0] else {
                    throw CodecError.unsupported("PNG depth, colour type or interlace \(form) waits on IC-4")
                }
                channels = form[1] == 6 ? 4 : 3
            }
            if type == "IDAT" { idat += b[(at + 8)..<(at + 8 + length)] }
            at += 12 + length
        }
        guard channels > 0, (1...PNG.maxSide).contains(width), (1...PNG.maxSide).contains(height) else {
            throw CodecError.damaged("no usable IHDR")
        }
        let stride = width * channels, raw = [UInt8](try Inflate.zlib(Data(idat), limit: height * (stride + 1)))
        guard raw.count == height * (stride + 1) else { throw CodecError.damaged("the image data is short") }
        var rows = [UInt8](repeating: 0, count: height * stride)
        for y in 0..<height {
            let filter = raw[y * (stride + 1)], row = y * stride, src = y * (stride + 1) + 1
            guard filter <= 4 else { throw CodecError.damaged("filter type \(filter)") }
            for x in 0..<stride {
                let a = x >= channels ? Int(rows[row + x - channels]) : 0, up = y > 0 ? Int(rows[row - stride + x]) : 0
                let c = x >= channels && y > 0 ? Int(rows[row - stride + x - channels]) : 0
                let p = a + up - c, (pa, pb, pc) = (abs(p - a), abs(p - up), abs(p - c))
                let predictor = switch filter {
                case 1: a
                case 2: up
                case 3: (a + up) / 2
                case 4: pa <= pb && pa <= pc ? a : (pb <= pc ? up : c)
                default: 0
                }
                rows[row + x] = UInt8(truncatingIfNeeded: Int(raw[src + x]) + predictor)
            }
        }
        var rgba = rows
        if channels == 3 {
            rgba = [UInt8](repeating: 255, count: width * height * 4)
            for i in 0..<(width * height) { rgba[(i * 4)..<(i * 4 + 3)] = rows[(i * 3)..<(i * 3 + 3)] }
        }
        return try PixelBuffer(rgba8: rgba, width: width, height: height)
    }

    static func bigEndian(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (24 - 8 * $0)) } }

    static let crcTable: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    /// The PNG chunk CRC (ISO 3309, as the W3C PNG spec's annex D gives it).
    static func crc32<Bytes: Collection<UInt8>>(_ bytes: Bytes) -> UInt32 {
        crcTable.withUnsafeBufferPointer { table in
            var c = UInt32.max
            for byte in bytes { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
            return c ^ UInt32.max
        }
    }
}
