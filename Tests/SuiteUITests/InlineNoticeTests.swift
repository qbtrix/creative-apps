// InlineNoticeTests.swift: SuiteUI's InlineNotice, the one notice row every
// app shows at the top of a content area: each kind has its own symbol and
// state color (an error is never drawn as a warning), a caller's symbol wins,
// the close is drawn only when passed, and detail lines make the row taller
// rather than clip. macOS only.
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
}

/// The failure lines start where the sentence's text does, not under its symbol (mac finish pass). SwiftUI's
/// text nodes carry no string here, so the sentence is the higher of the two text frames and the line the lower.
/// The sentence's frame is its Label's, which starts at the symbol, so the line sits one symbol and gap right of it.
@MainActor @Test func detailLinesAlignWithTheSentenceNotTheSymbol() {
    for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
        NSApplication.shared.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: attribute))
    }
    let notice = InlineNotice("1 file couldn't be imported.", kind: .warning, identifier: "n", detail: ["a.jpg: not an image file"])
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: notice)
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    spinUntil(timeout: 3) { textFrames(in: window).count >= 2 }
    // Screen coordinates: the higher frame has the larger y.
    let frames = textFrames(in: window).sorted { $0.minY > $1.minY }
    #expect(frames.count == 2, "text frames: \(frames)")
    if let sentence = frames.first, let line = frames.last, frames.count == 2 {
        let inset = line.minX - sentence.minX
        #expect(inset >= 12 && inset <= 32, "the detail line starts \(inset) pt right of the symbol; it should start under the text")
    }
}

/// The frame of every laid-out static text under `element`.
@MainActor private func textFrames(in element: Any, depth: Int = 0) -> [CGRect] {
    let node = element as AnyObject
    var found: [CGRect] = []
    if (node.accessibilityRole?() ?? nil) == .staticText, let frame = node.accessibilityFrame?(), frame.width > 0 {
        found.append(frame)
    }
    guard depth < 16 else { return found }
    for child in (node.accessibilityChildren?() ?? nil) ?? [] { found += textFrames(in: child, depth: depth + 1) }
    return found
}
