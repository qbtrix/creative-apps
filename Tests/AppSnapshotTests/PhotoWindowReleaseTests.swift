// PhotoWindowReleaseTests.swift: a closed Photo window frees its document. The window hosts a small image,
// takes one brush drag on its canvas (press, samples, release) and closes; a few run-loop turns later its
// PhotoSession (the workspace: every layer's pixels and the undo history) and its CanvasRenderer (the tiles,
// their surfaces and the GPU's resident textures) must be gone. They were not: the stroke pacer kept the
// drag's closure, which holds the window's state, the pacer included, so every window that had taken a drag
// stayed in memory for the life of the process, and a test process that opened hundreds grew by gigabytes.
// macOS only.
#if canImport(AppKit)
import AppKit
import PhotoModel
import SuiteKernel
import SuiteUI
import SwiftUI
import Testing

@testable import PhotoApp

@MainActor @Suite struct PhotoWindowReleaseTests {
    @Test(.timeLimit(.minutes(2))) func aClosedWindowThatTookADragFreesItsDocument() async throws {
        weak var session: PhotoSession?
        weak var renderer: CanvasRenderer?
        do {
            var model = PhotoWorkspace()
            try model.newImage(DocumentSetup(width: 400, height: 300))
            model.selectTool(.brush)
            let held = PhotoSession(model)
            session = held
            let w = RenderBudgetWindow(PhotoWindow(session: held))
            defer { w.close() }
            let canvas = try #require(await w.first(CanvasHostView.self))
            for _ in 0..<200 where renderer?.revision == nil {
                renderer = CanvasRenderer.rendering(into: canvas)
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(renderer?.revision != nil, "the canvas never showed its first picture")
            let box = canvas.convert(canvas.bounds, to: nil)
            let before = held.workspace.revision
            try await w.drag(from: CGPoint(x: box.midX - 40, y: box.midY), by: CGVector(dx: 80, dy: 0), samples: 20)
            for _ in 0..<100 where held.workspace.revision == before { try await Task.sleep(for: .milliseconds(20)) }
            try #require(held.workspace.revision != before, "the drag never reached the workspace")
            try await w.settle()
        }
        // AppKit and SwiftUI let go of a closed window over the next run-loop turns (RenderBudgetWindowLifetimeTests).
        let deadline = Date().addingTimeInterval(5)
        var turns = 0
        while session != nil || renderer != nil, Date() < deadline || turns < 50 {
            autoreleasepool { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
            await Task.yield()
            turns += 1
        }
        #expect(session == nil, "the closed window's document is still alive after \(turns) run-loop turns")
        #expect(renderer == nil, "the closed window's renderer is still alive after \(turns) run-loop turns")
    }
}
#endif
