// InlineNoticeTests.swift: SuiteUI's InlineNotice, the one notice row every
// app shows at the top of a content area: each kind has its own symbol and
// state color (an error is never drawn as a warning), a caller's symbol wins,
// the close is drawn only when passed, and detail lines make the row taller
// rather than clip and start under the sentence, not under the symbol. macOS only.
import AppKit
@testable import SuiteUI
import SwiftUI
import Testing

@MainActor @Suite struct InlineNoticeTests {
    @Test func eachKindHasItsSymbolAndColor() {
        #expect(NoticeKind.info.symbol == "info.circle" && NoticeKind.info.color == SuiteColor.textSecondary)
        #expect(NoticeKind.success.symbol == "checkmark.circle" && NoticeKind.success.color == SuiteColor.stateSuccess)
        #expect(NoticeKind.warning.symbol == "exclamationmark.triangle" && NoticeKind.warning.color == SuiteColor.stateWarning)
        #expect(NoticeKind.error.symbol == "exclamationmark.octagon" && NoticeKind.error.color == SuiteColor.stateError)
    }

    @Test func aCallersSymbolWinsAndTheCloseIsOptional() {
        let plain = InlineNotice("Imported 26 photos.", kind: .success, identifier: "n")
        #expect(plain.systemImage == "checkmark.circle" && plain.close == nil)
        let removed = InlineNotice("Cards.design removed from Recents.", kind: .info, systemImage: "trash", identifier: "n",
                                   close: ToolbarAction("Close", systemImage: "xmark", identifier: "n.close"))
        #expect(removed.systemImage == "trash" && removed.close?.identifier == "n.close")
    }

    @Test func detailLinesMakeTheRowTaller() {
        let one = NSHostingView(rootView: InlineNotice("1 file couldn't be imported.", kind: .warning, identifier: "n").frame(width: 600))
        let listed = NSHostingView(rootView: InlineNotice(
            "1 file couldn't be imported.", kind: .warning, identifier: "n", detail: ["a.jpg: not an image file", "b.jpg: unreadable"]
        ).frame(width: 600))
        #expect(one.fittingSize.height > 0)
        #expect(listed.fittingSize.height > one.fittingSize.height, "the detail lines should stack under the message")
    }

    /// A detail line reads as part of the sentence above it: its ink starts where the sentence's text
    /// starts (after the symbol and its gap), not under the symbol.
    @Test func detailLinesStartUnderTheSentence() throws {
        let renderer = ImageRenderer(content: InlineNotice(
            "Imported 3 photos.", kind: .warning, identifier: "n", detail: ["a.jpg: not an image file"], band: false
        ).frame(width: 400))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let ink = try #require(Self.inkColumns(image))
        #expect(ink.count == 2, "a sentence row and a detail row")
        let sentence = try #require(ink.first), detail = try #require(ink.last)
        // The sentence row's first ink run is the symbol; its text starts at the next run after a gap.
        let gap = try #require(sentence.indices.dropLast().first { sentence[$0 + 1] - sentence[$0] > 2 })
        let symbolEnd = sentence[gap]
        let textStart = try #require(sentence.first { $0 > symbolEnd })
        let detailStart = try #require(detail.first)
        #expect(abs(detailStart - textStart) <= 2, "detail starts at \(detailStart), sentence text at \(textStart)")
    }

    /// For each horizontal band of rows with ink, the sorted x of every column holding ink.
    static func inkColumns(_ image: CGImage) -> [[Int]]? {
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        func inked(_ x: Int, _ y: Int) -> Bool { pixels[(y * w + x) * 4 + 3] > 60 }
        var bands: [[Int]] = [], current: Set<Int>? = nil
        for y in 0..<h {
            let row = (0..<w).filter { inked($0, y) }
            if row.isEmpty {
                if let band = current { bands.append(band.sorted()); current = nil }
            } else {
                current = (current ?? []).union(row)
            }
        }
        if let band = current { bands.append(band.sorted()) }
        return bands
    }
}
