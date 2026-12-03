// SuiteSliderWorkTests.swift: a bar slider's app-side step numbers (#6462 box 1). A real drag across an
// InspectorSliderRow, sent as NSEvents through a hosted window with a scrub probe in place, records every
// `bar-slider` step's own `.work` and `.frame` too (UpdateWork), the series the real-perf journeys read so a
// slider's p95 leaves out XCUITest's element queries. The test process is never the active app, so the root opts
// in to activation clicks. The window's bodies don't count in any test's body runs. macOS only.
#if canImport(AppKit)
import AppKit
import SwiftUI
import Testing

@testable import SuiteUI

@MainActor @Suite struct SuiteSliderWorkTests {
    @MainActor final class Samples { var all: [ProbeSample] = [], changes = 0 }

    struct Host: View {
        let samples: Samples
        @State private var value = 10.0
        var body: some View {
            InspectorSliderRow("Opacity", value: value, in: 0...100, decimals: 0) { value = $0; samples.changes += 1 }
                .accessibilityIdentifier("work.opacity")
                .frame(width: SuiteSize.editorPanelWidth)
        }
    }

    @Test(.timeLimit(.minutes(1))) func aBarDragRecordsEachStepsWorkAndFrame() async throws {
        let samples = Samples()
        let w = RenderBudgetWindow(
            Host(samples: samples).environment(\.scrubProbe, ScrubProbe { samples.all.append($0) }).allowsWindowActivationEvents(),
            size: CGSize(width: SuiteSize.editorPanelWidth, height: 60), underTest: false)
        defer { w.close() }
        try await w.settle(600)
        let track = try #require(await w.element("work.opacity"), "no Opacity row (work.opacity)")
        let start = CGPoint(x: track.minX + track.width / 4, y: track.midY)
        try await w.drag(from: start, samples: 40) { CGPoint(x: start.x + 2 * Double($0), y: start.y) }
        try await w.settle(300)

        let count = { (series: String) in samples.all.filter { $0.series == series }.count }
        #expect(samples.changes > 0, "the drag never moved the bar, so it timed nothing")
        let bar = ScrubProbe.barSeries
        #expect(count(bar) > 0, "the drag recorded no \(bar) step")
        #expect(count(UpdateWork.series(bar)) == count(bar), "\(count(UpdateWork.series(bar))) .work samples for \(count(bar)) steps")
        #expect(count(UpdateWork.frameSeries(bar)) == count(bar), "\(count(UpdateWork.frameSeries(bar))) .frame samples for \(count(bar)) steps")
        #expect(samples.all.allSatisfy { $0.shownAt >= $0.eventTime }, "a sample ended before its event")
    }
}
#endif
