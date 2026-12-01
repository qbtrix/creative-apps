// DesignWindowFitTests.swift: a Design window opens with its page fitted to
// the canvas it settles at, not to the first size the canvas reports. The
// split view lays the canvas out a few times on the way up (about 212 × 311,
// then 540 × 771, then 748 × 771 in a 1280 × 820 window); a fit taken at the
// first size left the 1440 × 1024 page about 80 pt wide. At Design's narrowest
// window the canvas, between the sidebar's pane and the inspector's, keeps its
// 440 pt minimum (#3080; the floating sidebar's pane is 8 pt past its column,
// SuiteSize.sidebarMargin). The window is hosted
// off screen through the render-budget harness, nested in BodyCountSuites so
// it never runs beside the suites that count window bodies. macOS only.
#if canImport(AppKit)
import AppKit
import DesignModel
import SuiteUI
import SwiftUI
import Testing

@testable import DesignApp

extension BodyCountSuites {
    @MainActor @Suite struct DesignWindowFitTests {
        @Test(.timeLimit(.minutes(2))) func theFirstPageFitsTheSettledCanvas() async throws {
            var cards = DesignFixtures.cards
            cards.useServices(.fake)
            let w = RenderBudgetWindow(DesignWindow(seed: cards))
            defer { w.close() }
            try await w.settle(800)
            let page = try #require(await w.element("suite.canvas.artboard"), "no artboard")
            // A fit to the settled canvas (about 748 × 771, less the palette) draws the page
            // several hundred points wide; one taken at the first layout pass draws it under 100.
            #expect(page.width > 400, "the page is \(page.width) pt wide")
            #expect(abs(page.width / page.height - 1440.0 / 1024.0) < 0.02)
        }

        /// #3080 (blueprint design.md 7.3 rule 1): at Design's narrowest window the canvas, between the
        /// split view's dividers, keeps the suite's 440 pt content minimum beside the 200 pt sidebar.
        @Test(.timeLimit(.minutes(2))) func theCanvasKeepsItsMinimumAtTheNarrowestWindow() async throws {
            var cards = DesignFixtures.cards
            cards.useServices(.fake)
            let size = CGSize(width: DesignEditor.windowMinimumWidth, height: SuiteSize.windowMinimum.height)
            let w = RenderBudgetWindow(DesignWindow(seed: cards), size: size)
            defer { w.close() }
            try await w.settle(800)
            let sidebar = try #require(await w.element("suite.sidebar"), "no suite.sidebar")
            let inspector = try #require(await w.element("suite.inspector"), "no suite.inspector")
            // The canvas's own element spans the whole detail pane, under the floating sidebar; what
            // shows of it runs from the sidebar's pane to the inspector's, as the journey reads it.
            let panes = await w.splitViews().flatMap { split in split.arrangedSubviews.map { split.convert($0.frame, to: nil) } }
                .filter { $0.width < size.width - 1 }
            let left = try #require(panes.first { $0.minX <= sidebar.midX && sidebar.midX <= $0.maxX }, "no sidebar pane in \(panes)")
            let right = try #require(panes.first { $0.minX <= inspector.midX && inspector.midX <= $0.maxX }, "no inspector pane in \(panes)")
            let canvas = right.minX - left.maxX
            #expect(canvas >= SuiteSize.contentMinimum.width - 0.5,
                    "the canvas in a \(size.width) pt window is \(canvas) pt (sidebar pane \(left), inspector pane \(right))")
        }
    }
}
#endif
