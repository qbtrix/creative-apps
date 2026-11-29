// DesignRulerPlayheadTests.swift: the live-doc hero's ruler read (#6373 box 3a, #6409). On animated(500) a real
// mouse sweep of the Frame Ruler, then a drag from frame 0 to 60, sent as NSEvents through the hosted window at the
// points DesignRealPerfJourneyTests aims at, must leave the workspace's playhead on that frame and the playhead pill
// (`suite.timeline.playhead`) labelled with it, the field the journey reads: XCUITest reads a SwiftUI value as
// empty (#262), so the ruler's "Frame N" value read -1 there whatever the drag did. The window never becomes key,
// so the test turns on `timelineTakesActivationClicks` for the ruler to take its clicks. macOS only.
#if canImport(AppKit)
import AppKit
@testable import DesignModel
import SwiftUI
import Testing
@testable import DesignApp
@testable import SuiteUI

@MainActor @Suite struct DesignRulerPlayheadTests {
    /// The frame the journey reads off the playhead pill: its label as a number, -1 when it isn't one.
    static func frameShown(_ label: String?) -> Int { Int(label ?? "") ?? -1 }

    @Test(.timeLimit(.minutes(2))) func aRealRulerDragMovesThePlayheadItReads() async throws {
        let w = RenderBudgetWindow(DesignWindow(seed: DesignFixtures.animated(500), live: DesignLiveDrag())
            .environment(\.timelineTakesActivationClicks, true), size: CGSize(width: 1700, height: 1000))
        defer { w.close() }
        try await w.settle(1200)
        let perform = try #require(DesignWindow.lastPerform, "the window never started")
        let ruler = try #require(await w.element("suite.timeline.ruler"), "a keyed document showed no Frame Ruler")
        // The journey's tick: 8 pt in, the ruler's width less 24 pt across frames 0...299.
        let tick = { (frame: Double) in CGPoint(x: ruler.minX + 8 + frame * (ruler.width - 24) / 299, y: ruler.midY) }
        let shown = { Self.frameShown(w.label("suite.timeline.playhead")) }

        try await w.drag(from: tick(0), samples: 60) { tick(299 * Double($0) / 60) }
        try await w.settle(600)
        perform(.pause)  // nothing plays: it records the window's workspace
        let swept = DesignWindow.lastWorkspace?.playhead ?? -1
        #expect(swept > 250, "the sweep left the playhead at \(swept)")
        #expect(shown() > 250, "the pill reads frame \(shown()) after the sweep (label \(w.label("suite.timeline.playhead") ?? "nil"))")

        try await w.drag(from: tick(0), samples: 30) { tick(60 * Double($0) / 30) }
        try await w.settle(600)
        perform(.pause)
        let dragged = DesignWindow.lastWorkspace?.playhead ?? -1
        #expect((58...62).contains(dragged), "the ruler drag to 60 left the playhead at \(dragged)")
        #expect((58...62).contains(shown()), "the pill reads frame \(shown()) after the drag to 60")
    }
}
#endif
