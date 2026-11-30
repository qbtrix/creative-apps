// InlineNoticeTests.swift: SuiteUI's InlineNotice, the one notice row every
// app shows at the top of a content area: each kind has its own symbol and
// state color (an error is never drawn as a warning), a caller's symbol wins,
// the close is drawn only when passed, and detail lines make the row taller
// rather than clip, a row keeps one height with or without buttons (the
// content under it doesn't jump when a selection adds them), and a detail
// line starts under the message, not under the symbol. macOS only.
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

    @Test func buttonsDontMakeTheRowTaller() {
        let bare = NSHostingView(rootView: InlineNotice("Cards.design is missing.", kind: .warning, identifier: "n").frame(width: 600))
        let withButton = NSHostingView(rootView: InlineNotice("Cards.design is missing.", kind: .warning, identifier: "n") {
            Button("Remove from Recents") {}
        }.frame(width: 600))
        #expect(bare.fittingSize.height == withButton.fittingSize.height)
    }

    @Test func aDetailLineStartsUnderTheMessage() {
        let app = NSApplication.shared
        for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
            app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: attribute))
        }
        let size = CGSize(width: 600, height: 120)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: InlineNotice(
            "1 file couldn't be imported.", kind: .warning, identifier: "n", detail: ["notes.txt: not an image file"]
        ).frame(width: size.width, height: size.height, alignment: .top))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        var frames: [String: CGRect] = [:]
        _ = spinUntil {
            frames = Self.nodes(in: window)
            return frames["n.message"] != nil && frames["n.detail"] != nil
        }
        let message = frames["n.message"], detail = frames["n.detail"]
        #expect(message != nil && detail != nil, "read \(frames.keys.sorted())")
        if let message, let detail {
            #expect(abs(message.minX - detail.minX) < 1, "detail starts at \(detail.minX), message at \(message.minX)")
        }
    }

    /// Each `n.*` element's accessibility frame.
    private static func nodes(in element: Any) -> [String: CGRect] {
        let node = element as AnyObject
        let id = (node.accessibilityIdentifier?() ?? nil) ?? ""
        var found = id.hasPrefix("n.") ? [id: node.accessibilityFrame?() ?? .zero] : [:]
        for child in (node.accessibilityChildren?() ?? nil) ?? [] { found.merge(nodes(in: child)) { a, _ in a } }
        return found
    }
}
