// PhotoWindowReleaseTests.swift: a closed Photo window frees its document. The window hosts a small image,
// takes one brush drag on its canvas (press, samples, release) and closes; a few run-loop turns later its
// PhotoSession (the workspace: every layer's pixels and the undo history) and its CanvasRenderer (the tiles,
// their surfaces and the GPU's resident textures) must be gone. Three things can hold them, each through a
// closure that captures the window's state: a ScrubField's key handler (the inspector's fields), the stroke
// pacer's last drag, and the renderer's watch on the View > Rendering choice, which outlives every window.
// A window kept this way stays for the life of the process; a test process that opens a few hundred grew
// past 10 GB. macOS only.
#if canImport(AppKit)
import AppKit
import PhotoModel
import SuiteKernel
import SuiteUI
import SwiftUI
import Testing

@testable import PhotoApp

@MainActor @Suite struct PhotoWindowReleaseTests {
    /// What must not outlive the window.
    struct Opened {
        weak var session: PhotoSession?
        weak var renderer: CanvasRenderer?
    }

    /// Opens a window on a 400 x 300 image, paints one stroke across its canvas and closes it. The window and
    /// the session live only in this call, so nothing of the test's keeps them once it returns. With `rendering`
    /// the window follows that View > Rendering choice, as every window in the app does.
    static func strokeAndClose(following rendering: PhotoRendering? = nil) async throws -> Opened {
        var model = PhotoWorkspace()
        try model.newImage(DocumentSetup(width: 400, height: 300))
        model.selectTool(.brush)
        let session = PhotoSession(model)
        var opened = Opened(session: session)
        let w = RenderBudgetWindow(AnyView(PhotoWindow(session: session).environment(\.photoRendering, rendering)))
        defer { w.close() }
        let canvas = try #require(await w.first(CanvasHostView.self))
        for _ in 0..<200 where opened.renderer?.revision == nil {
            opened.renderer = CanvasRenderer.rendering(into: canvas)
            try await Task.sleep(for: .milliseconds(20))
        }
        let shown = opened.renderer?.revision != nil
        try #require(shown, "the canvas never showed its first picture")
        let box = canvas.convert(canvas.bounds, to: nil)
        let before = session.workspace.revision
        try await w.drag(from: CGPoint(x: box.midX - 40, y: box.midY), by: CGVector(dx: 80, dy: 0), samples: 20)
        for _ in 0..<100 where session.workspace.revision == before { try await Task.sleep(for: .milliseconds(20)) }
        let painted = session.workspace.revision != before
        try #require(painted, "the drag never reached the workspace")
        try await w.settle()
        return opened
    }

    @Test(.timeLimit(.minutes(2))) func aClosedWindowThatTookADragFreesItsDocument() async throws {
        try await Self.expectFreed(try await Self.strokeAndClose())
    }

    /// The app's windows follow View > Rendering; the choice outlives every window, so what it calls on a change
    /// must go with the window.
    @Test(.timeLimit(.minutes(2))) func aClosedWindowThatFollowedTheRenderingChoiceFreesItsDocument() async throws {
        let rendering = BodyCountSuites.RenderBudgetPhotoLiveTransformTests.rendering(.cpu)
        try await Self.expectFreed(try await Self.strokeAndClose(following: rendering))
    }

    static func expectFreed(_ opened: Opened) async throws {
        // AppKit and SwiftUI let go of a closed window over the next run-loop turns (RenderBudgetWindowLifetimeTests).
        let deadline = Date().addingTimeInterval(5)
        var turns = 0
        while opened.session != nil || opened.renderer != nil, Date() < deadline || turns < 50 {
            autoreleasepool { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
            await Task.yield()
            turns += 1
        }
        // Plain Bools: a failed expectation reflects its operands, and these hold a document.
        let (document, renderer) = (opened.session != nil, opened.renderer != nil)
        #expect(!document, "the closed window's document is still alive after \(turns) run-loop turns")
        #expect(!renderer, "the closed window's renderer is still alive after \(turns) run-loop turns")
    }
}
#endif
