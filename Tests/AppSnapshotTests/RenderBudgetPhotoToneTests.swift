// RenderBudgetPhotoToneTests.swift (tone-controls PT-5, the quality row "render: 120-step Temperature drag"):
// what the tone rows cost the real Photo window, on the render budget harness (RenderBudgetHarness.swift).
// It hosts PhotoWindow on the sample picture with the Adjust panel up and steps the Temperature row
// (`suite.tone.temperature`) 120 times, as VoiceOver adjusts it. Each step is one `tone.set` under the
// row's drag token, and those samples run on the window's live copy (LiveTransformCopy+Kernel.swift),
// so the window's editor body runs at most 3 times, counted on a SuiteUI BodyTally in this window's
// environment (debug only), since the process-wide counter also counts the snapshot suites' editors. The window takes the copy
// back once the steps go quiet, so the test reads the workspace after waiting, up to 2 s, for
// Temperature to reach the top of its range (each VoiceOver step is its own gesture and undo step,
// and reads the row's value off the live copy). `temperatureDragTiming` gates the step p95
// (budget 16 ms, target 8.3) in the perf nightly; it stays disabled until the supervisor lists it in
// Tests/perf-suites.txt. Nested in BodyCountSuites, as every suite that reads a body counter is. macOS only.
#if canImport(AppKit)
import AppKit
import PhotoModel
import SuiteImaging
import SuiteUI
import SwiftUI
import Testing

@testable import PhotoApp

extension BodyCountSuites {
    @MainActor @Suite struct RenderBudgetPhotoToneTests {
        static let samples = 120

        @Test(.timeLimit(.minutes(2))) func temperatureDragInThreeBodies() async throws {
            let drag = try await Self.run()
            #expect(drag.found, "the Temperature row isn't adjustable")
            #expect(drag.step.steps >= Self.samples, "\(drag.step)")
            // Each step reads the row's value off the live copy; rows that read the workspace would send 1 each time.
            #expect(drag.after.adjustments.tone.value(.temperature) == ToneSlider.temperature.range.upperBound,
                    "120 steps from \(drag.before) took Temperature to \(drag.after.adjustments.tone.value(.temperature)), not the top")
            #expect(drag.after.undoActionName == "Undo Temperature", "the last step is \(drag.after.undoActionName)")
            expectBodies(drag.step, atMost: 3, target: 3)
        }

        @Test(.disabled("waits on a Tests/perf-suites.txt line"), .timeLimit(.minutes(2)))
        func temperatureDragTiming() async throws {
            let drag = try await Self.run()
            // Runs in the perf nightly only (Tests/perf-suites.txt): a step time can go red on a loaded runner.
            expectP95(drag.step, atMost: 16, target: 8.3)
            #expect(drag.found, "the Temperature row isn't adjustable")
        }

        struct Drag {
            let step: RenderStep
            /// Whether the window's Temperature row took VoiceOver steps.
            let found: Bool
            /// Temperature before the drag.
            let before: Double
            /// The window's workspace once Temperature reached the top of its range.
            let after: PhotoWorkspace
        }

        /// The 120-step Temperature drag on the hosted window, and the workspace it lands.
        static func run() async throws -> Drag {
            let model = try PhotoWorkspace.fixture(.sample)
            let before = model.adjustments.tone.value(.temperature)
            let tally = BodyTally()
            let w = RenderBudgetWindow(PhotoWindow(model: model).environment(\.bodyTally, tally))
            defer { w.close() }
            let bodies = { Self.bodies(tally) }
            let edited = try #require(await w.first(PhotoWindowEditedView.self))
            try await w.settle(untilStable: bodies)
            _ = try #require(await w.element("suite.tone.temperature"), "no Temperature row in the Adjust panel")
            var found = false
            let step = try await w.measure("photo tone temperature drag, 120 steps", bodies: bodies) {
                found = try await w.adjust("suite.tone.temperature", steps: Self.samples)
            }
            let after = try #require(await RenderBudgetPhotoTransformTests.landed(edited) {
                $0.adjustments.tone.value(.temperature) == ToneSlider.temperature.range.upperBound
            })
            return Drag(step: step, found: found, before: before, after: after)
        }

        /// This window's editor body runs (debug only). Not `PhotoEditor.bodyRuns`, which also counts the editors
        /// that snapshot suites running alongside draw.
        static func bodies(_ tally: BodyTally) -> Int? {
            #if DEBUG
            return tally.runs(of: PhotoEditor.self)
            #else
            return nil
            #endif
        }
    }
}
#endif
