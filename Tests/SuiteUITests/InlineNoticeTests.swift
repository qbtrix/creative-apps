// InlineNoticeTests.swift: SuiteUI's InlineNotice, the one notice row every
// app shows at the top of a content area: each kind has its own symbol and
// state color (an error is never drawn as a warning), a caller's symbol wins,
// the close is drawn only when passed, and detail lines make the row taller
// rather than clip, starting under the sentence, not under its symbol.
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

    /// Mac finish: a failure line under an import notice starts where the sentence starts, past the symbol.
    @Test func detailLinesStartUnderTheSentence() throws {
        let notice = InlineNotice("M", kind: .warning, identifier: "n", detail: ["M"], band: false)
            .padding(SuiteSpacing.m).background(Color.white).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: notice.frame(width: 200))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let rep = NSBitmapImageRep(cgImage: image)
        // Rows above the middle of the ink hold the symbol and sentence; rows below it, the detail line.
        func inkColumns(_ y: Int) -> [Int] {
            (0..<rep.pixelsWide).filter { x in
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                return c.alphaComponent > 0.5 && (c.redComponent + c.greenComponent + c.blueComponent) / 3 < 0.85  // orange ink counts
            }
        }
        let inked = (0..<rep.pixelsHigh).filter { !inkColumns($0).isEmpty }
        let top = try #require(inked.first), bottom = try #require(inked.last)
        let mid = (top + bottom) / 2
        let symbolX = try #require(inked.filter { $0 < mid }.compactMap { inkColumns($0).min() }.min())
        let detailX = try #require(inked.filter { $0 > mid }.compactMap { inkColumns($0).min() }.min())
        #expect(detailX > symbolX + 8, "the detail line starts at \(detailX), under the symbol at \(symbolX)")
    }
}
