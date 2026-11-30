// DesignRulerPlayheadTests.swift: the live-doc hero's ruler read (#6373 box 3a, #6409). On animated(500) a real
// mouse sweep of the Frame Ruler, then a drag from frame 0 to 60, sent as NSEvents through the hosted window at the
// points DesignRealPerfJourneyTests aims at, must leave the workspace's playhead on that frame and the playhead pill
// (`suite.timeline.playhead`) labelled with it, the field the journey reads: XCUITest reads a SwiftUI value as
// empty (#262), so the ruler's "Frame N" value read -1 there whatever the drag did. The window never becomes key,
// so the test turns on `timelineTakesActivationClicks` for the ruler to take its clicks. The second test drives
// the same sweep and the keyed drag at 60 with a canvas probe in place and reads the `.work` samples UpdateWork
// records, the number the journey gates (#6373 box 3b): every step records one, and on a release build the p95
// of each series is at or under 8 ms. It nests in BodyCountSuites: it reads DesignWindow's static lastPerform and
// lastWorkspace, which a body-count suite's window running alongside would overwrite. macOS only.
#if canImport(AppKit)
import AppKit
@testable import DesignModel
import SwiftUI
import Testing
@testable import DesignApp
@testable import SuiteUI

extension BodyCountSuites {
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

        /// Timing gates on a release build only.
        static let timed = !_isDebugAssertConfiguration()

        /// The p95 in milliseconds of `samples` on `series`; nil without one.
        static func p95(_ samples: [ProbeSample], _ series: String) -> Double? {
            let spans = samples.filter { $0.series == series }.map { ($0.shownAt - $0.eventTime) * 1000 }.sorted()
            guard !spans.isEmpty else { return nil }
            return spans[min(Int((Double(spans.count) * 0.95).rounded(.up)) - 1, spans.count - 1)]
        }

        @Test(.timeLimit(.minutes(2))) func theRulerSweepAndKeyedMoveRecordTheirOwnWork() async throws {
            var samples: [ProbeSample] = []
            let w = RenderBudgetWindow(DesignWindow(seed: DesignFixtures.animated(500), live: DesignLiveDrag())
                .environment(\.timelineTakesActivationClicks, true)
                .environment(\.canvasProbe, CanvasProbe { samples.append($0) }), size: CGSize(width: 1700, height: 1000))
            defer { w.close() }
            try await w.settle(1200)
            let ruler = try #require(await w.element("suite.timeline.ruler"), "a keyed document showed no Frame Ruler")
            let board = try #require(await w.element("suite.canvas.artboard"), "no artboard")
            let tick = { (frame: Double) in CGPoint(x: ruler.minX + 8 + frame * (ruler.width - 24) / 299, y: ruler.midY) }

            try await w.drag(from: tick(0), samples: 60) { tick(299 * Double($0) / 60) }
            try await w.drag(from: tick(0), samples: 30) { tick(60 * Double($0) / 30) }
            try await w.settle(300)
            let page = CGSize(width: 1440, height: 1024)
            // Rectangle 1 (node-2) at frame 60 sits at 47, 40, 24 x 16 (DesignNodeTimeTests), as the journey aims.
            try await w.drag(from: w.point(CGPoint(x: 59, y: 48), on: page, in: board), samples: 60) {
                w.point(CGPoint(x: 59 + 10 * Double($0), y: 48 + 5 * Double($0)), on: page, in: board)
            }
            try await w.settle(300)

            let scrub = UpdateWork.series(TimelineRuler.scrubSeries), move = UpdateWork.series(CanvasProbe.dragSeries)
            let count = { (series: String) in samples.filter { $0.series == series }.count }
            #expect(count(scrub) > 0 && count(scrub) == count(TimelineRuler.scrubSeries),
                    "the ruler recorded \(count(scrub)) work samples for \(count(TimelineRuler.scrubSeries)) steps")
            #expect(count(move) > 0 && count(move) == count(CanvasProbe.dragSeries),
                    "the keyed move recorded \(count(move)) work samples for \(count(CanvasProbe.dragSeries)) steps")
            #expect(samples.allSatisfy { $0.shownAt >= $0.eventTime }, "a work sample ended before its event")
            let scrubP95 = Self.p95(samples, scrub), moveP95 = Self.p95(samples, move)
            print("UPDATE-WORK ruler-scrub p95 \(scrubP95 ?? -1) ms over \(count(scrub)), canvas-drag p95 \(moveP95 ?? -1) ms over \(count(move))")
            guard Self.timed else { return }
            #expect((scrubP95 ?? .infinity) <= 8, "ruler-scrub.work p95 \(scrubP95 ?? -1) ms over 8 ms")
            #expect((moveP95 ?? .infinity) <= 8, "canvas-drag.work p95 \(moveP95 ?? -1) ms over 8 ms")
        }
    }
}
#endif
