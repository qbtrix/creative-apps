// RenderBudgetFlareRotationTests.swift (#6461): what a TRANSFORM scrub costs Flare's real window. New Sample
// Animation with Ball selected; `run` drags the inspector's Rotation bar (`flare.inspector.rotation`) 120 samples.
// The values go to the window's FlareLiveScrub copy, which only the stage and the TRANSFORM rows read, and land once
// at mouse-up, so the window's body (its menus, sidebar, timeline and the other inspector rows) runs for the landing,
// never per sample. `bodies` gates that (the merge gate); `timing` judges the step p95 against the render contract's
// 8 ms and waits on a Tests/perf-suites.txt line. The test process is never the active app, so the root opts in to
// activation clicks. Nested in BodyCountSuites, as every suite that reads a body counter is. macOS debug builds only:
// the body counters exist only there.
#if canImport(AppKit) && DEBUG
import AppKit
import FlareModel
import SwiftUI
import Testing

@testable import FlareApp

extension BodyCountSuites {
    @MainActor @Suite struct RenderBudgetFlareRotationTests {
        @Test(.timeLimit(.minutes(2))) func bodies() async throws {
            let scrub = try await Self.run()
            expectBodies(scrub, atMost: 3, target: 1)  // dev: one window body per sample before #6461
        }

        @Test(.disabled("waits on a Tests/perf-suites.txt line"), .timeLimit(.minutes(2))) func timing() async throws {
            let scrub = try await Self.run()
            expectP95(scrub, atMost: 16, target: 8)
        }

        static func run() async throws -> RenderStep {
            var model = FlareWorkspace(services: .built)
            model.newSampleAnimation()
            let before = Self.rotation(model)
            let w = RenderBudgetWindow(FlareWindow(model: model).allowsWindowActivationEvents())
            defer { w.close() }
            try await w.settle(500)
            try await w.settle(untilStable: { FlareWindow.bodyRuns })
            let bar = try #require(await w.element("flare.inspector.rotation"), "no Rotation bar with Ball selected")
            let start = CGPoint(x: bar.midX, y: bar.midY)
            let scrub = try await w.measure("flare rotation scrub, 120 samples", bodies: { FlareWindow.bodyRuns }) {
                try await w.drag(from: start) { CGPoint(x: start.x + Double($0), y: start.y) }
            }
            #expect(scrub.steps >= 120, "the scrub sent \(scrub.steps) steps")
            try await w.settle(100)
            let after = FlareWindow.shownModel.flatMap(Self.rotation)
            #expect(after != nil && after != before, "the scrub didn't turn Ball: \(String(describing: after))")
            return scrub
        }

        static func rotation(_ model: FlareWorkspace) -> Double? {
            model.animatedProperties.first { $0.name == "rotation" }?.value
        }
    }
}
#endif
