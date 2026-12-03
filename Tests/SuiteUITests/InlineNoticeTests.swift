// InlineNoticeTests.swift: SuiteUI's InlineNotice, the one notice row every
// app shows at the top of a content area: each kind has its own symbol and
// state color (an error is never drawn as a warning), a caller's symbol wins,
// the close is drawn only when passed, and detail lines make the row taller
// rather than clip and start under the message's text, not under its symbol.
// macOS only.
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

    /// A detail line (an import's `name: reason`) starts where the message's text does, past the symbol.
    @Test func detailLinesAlignWithTheMessageText() throws {
        let renderer = ImageRenderer(content: InlineNotice(
            "1 file couldn't be imported.", kind: .warning, identifier: "n", detail: ["notes.txt: not an image file"],
            band: false
        ).frame(width: 400).environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let (width, height) = (image.width, image.height)
        var px = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &px, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Each line of ink (rows with any opaque pixel), top to bottom, and its leftmost inked column.
        var lines: [Int] = []
        var inLine = false
        for row in 0..<height {
            let inked = (0..<width).filter { px[(row * width + $0) * 4 + 3] > 64 }
            if let first = inked.first {
                if inLine { lines[lines.count - 1] = min(lines[lines.count - 1], first) } else { lines.append(first) }
                inLine = true
            } else {
                inLine = false
            }
        }
        try #require(lines.count == 2, "a message line and one detail line, got \(lines.count)")
        #expect(lines[1] >= lines[0] + 12, "the detail line starts at x \(lines[1]), under the symbol at \(lines[0])")
    }
}
