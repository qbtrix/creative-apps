// InlineNoticeTests.swift: SuiteUI's InlineNotice, the one notice row every
// app shows at the top of a content area: each kind has its own symbol and
// state color (an error is never drawn as a warning), a caller's symbol wins,
// the close is drawn only when passed, and detail lines make the row taller
// rather than clip and hang under the sentence, not under the symbol. macOS only.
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

    /// A failure line starts where the sentence starts, right of the kind's symbol, read from the hosted AX tree.
    @Test func detailLinesHangUnderTheSentence() {
        let long = "b.jpg: " + String(repeating: "the file ends before its last scan line, ", count: 8)
        for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
            NSApplication.shared.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: attribute))
        }
        let notice = InlineNotice("1 file couldn't be imported.", kind: .warning, identifier: "n",
                                  detail: ["a.jpg: not an image file", long], band: false)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 80), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: notice.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        spinUntil(timeout: 3) { (frames(in: window)["a.jpg: not an image file"]?.width ?? 0) > 0 }
        let found = frames(in: window)
        guard let line = found["a.jpg: not an image file"], let row = found["#n"] else {
            Issue.record("no detail line or row in the tree: \(found.keys.sorted())")
            return
        }
        #expect(line.minX - row.minX >= 12, "the line starts at \(line.minX), under the symbol at \(row.minX)")
        // A line too long for the row truncates inside it rather than run past its trailing edge.
        let tail = found[long] ?? .zero
        #expect(tail.width > 0 && tail.maxX <= window.frame.maxX + 0.5, "the long line ends at \(tail.maxX), past \(window.frame.maxX)")
    }
}

/// Each labelled node's frame under `element`, keyed by its label or text value, or `#<identifier>` for an identified one.
@MainActor private func frames(in element: Any, depth: Int = 0) -> [String: CGRect] {
    let node = element as AnyObject
    var found = [String: CGRect]()
    let frame = node.accessibilityFrame?() ?? .zero
    let value: Any?? = node.accessibilityValue?()
    for text in [node.accessibilityLabel?() ?? nil, (value ?? nil) as? String] {
        if let text, !text.isEmpty { found[text] = frame }
    }
    if let id = node.accessibilityIdentifier?(), !id.isEmpty { found["#" + id] = frame }
    guard depth < 16 else { return found }
    let children = (node.accessibilityChildren?() ?? nil) ?? []
    for child in children { found.merge(frames(in: child, depth: depth + 1)) { old, _ in old } }
    return found
}
