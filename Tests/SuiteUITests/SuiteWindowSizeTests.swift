// SuiteWindowSizeTests.swift: the `-SuiteWindowSize WxH` parser SuiteWindow
// reads at launch (SuiteWindowSizer.swift). A good value gives its size, a
// malformed, zero or missing one gives nil, and the flag is found among other
// launch arguments. `fitted(_:in:)`, the math the sizer applies at launch and
// again when the visible frame moves (#1778): a launch size taller than the
// display's visible frame comes out that frame's height at its top, a frame
// that fits is unchanged, one past an edge moves inside, and an empty or
// non-finite visible frame changes nothing. The sizing view keeps its window
// inside a visible frame that shrinks later with no notification (the Dock
// growing for a tile mid-journey), and ends at AppKit's constrainFrameRect
// when that is tighter than the visible frame it was given (#5908). macOS only.
import AppKit
import SwiftUI
import Testing

@testable import SuiteUI

@Suite struct SuiteWindowSizeTests {
    /// The runner's 1024 x 768 display with its menu bar and Dock taken out, in points from the top left.
    static let visible = CGRect(x: 0, y: 31, width: 1024, height: 674)

    @Test func aLaunchSizeTallerThanTheVisibleFrameFillsItsHeight() {
        let requested = CGRect(x: 0, y: 31, width: 1024, height: 768)
        #expect(SuiteWindowSize.fitted(requested, in: Self.visible) == Self.visible)
        // Wider too: both sides clamp, and the frame still starts at the visible frame's corner.
        let huge = CGRect(x: 0, y: 31, width: 1400, height: 900)
        #expect(SuiteWindowSize.fitted(huge, in: Self.visible) == Self.visible)
    }

    @Test func aFrameThatFitsIsUnchanged() {
        let frame = CGRect(x: 100, y: 100, width: 800, height: 500)
        #expect(SuiteWindowSize.fitted(frame, in: Self.visible) == frame)
        #expect(SuiteWindowSize.fitted(Self.visible, in: Self.visible) == Self.visible)
    }

    @Test func aFrameHangingPastAnEdgeMovesInside() {
        // 3 pt below the visible frame's bottom (the window #1778 measured): up by 3, same size.
        let low = CGRect(x: 0, y: 34, width: 1024, height: 674)
        #expect(SuiteWindowSize.fitted(low, in: Self.visible) == Self.visible)
        let pastTheCorner = CGRect(x: 300, y: 0, width: 800, height: 600)
        #expect(SuiteWindowSize.fitted(pastTheCorner, in: Self.visible) == CGRect(x: 224, y: 31, width: 800, height: 600))
    }

    @Test func anEmptyOrNonFiniteVisibleFrameLeavesTheFrameAlone() {
        let frame = CGRect(x: 0, y: 31, width: 1024, height: 768)
        for visible in [
            CGRect.zero, CGRect(x: 0, y: 0, width: 1024, height: 0), CGRect(x: 0, y: 0, width: 0, height: 768),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 768), CGRect(x: CGFloat.nan, y: 0, width: 1024, height: 768),
        ] {
            #expect(SuiteWindowSize.fitted(frame, in: visible) == frame, "\(visible)")
        }
    }

    /// The Dock grew 63 pt well after launch and nothing was posted: the window still ends inside the visible frame.
    @MainActor @Test func theWindowFollowsAVisibleFrameThatShrinksLater() async throws {
        final class Screen { var visible = NSRect(x: 0, y: 0, width: 1024, height: 737) }
        let screen = Screen()
        let view = SuiteWindowSizingView(
            requested: CGSize(width: 1024, height: 768), every: .milliseconds(20), visible: { _ in screen.visible })
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        try await Task.sleep(for: .milliseconds(200))
        #expect(window.frame == screen.visible, "the launch size wasn't fitted: \(window.frame)")
        screen.visible = NSRect(x: 0, y: 63, width: 1024, height: 674)
        try await Task.sleep(for: .milliseconds(300))
        #expect(window.frame == screen.visible, "the window stayed at \(window.frame) when the visible frame shrank")
    }

    /// #5908: on the runner the app's `visibleFrame` read 677 where AppKit's own placement (and the
    /// journey) gave 674, so every sized window sat 3 pt into the Dock. The sizer takes AppKit's
    /// `constrainFrameRect(_:to:)` over its own fit: a window that constrains 3 pt shorter ends there.
    @MainActor @Test func theWindowKeepsAppKitsTighterConstraint() async throws {
        final class Constrained: NSWindow {
            override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
                var rect = frameRect
                if rect.minY < 3 { rect.size.height -= 3 - rect.minY; rect.origin.y = 3 }
                return rect
            }
        }
        let stale = NSRect(x: 0, y: 0, width: 1024, height: 677)
        let view = SuiteWindowSizingView(requested: CGSize(width: 1024, height: 768), every: .milliseconds(20), visible: { _ in stale })
        let window = Constrained(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        try await Task.sleep(for: .milliseconds(200))
        #expect(window.frame == NSRect(x: 0, y: 3, width: 1024, height: 674), "the window kept the stale fit: \(window.frame)")
    }

    @Test func theFlagGivesItsSize() {
        #expect(SuiteWindowSize.parse(["-SuiteWindowSize", "1024x768"]) == CGSize(width: 1024, height: 768))
    }

    @Test func aBadValueGivesNil() {
        for bad in ["1024", "x768", "1024x", "0x0", "0x768", "1024x0", "-1024x768", "axb", "1024x768x2", ""] {
            #expect(SuiteWindowSize.parse(["-SuiteWindowSize", bad]) == nil, "\(bad)")
        }
    }

    @Test func aMissingValueOrFlagGivesNil() {
        #expect(SuiteWindowSize.parse(["-SuiteWindowSize"]) == nil)
        #expect(SuiteWindowSize.parse(["LibraryApp"]) == nil)
        #expect(SuiteWindowSize.parse([]) == nil)
    }

    @Test func theFlagIsFoundAmongOtherArguments() {
        let arguments = ["LibraryApp", "-SuiteGallery", "editor-window", "-SuiteWindowSize", "1024x768", "-AppleLanguages", "(en)"]
        #expect(SuiteWindowSize.parse(arguments) == CGSize(width: 1024, height: 768))
    }
}
