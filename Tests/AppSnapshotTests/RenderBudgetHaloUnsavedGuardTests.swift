// RenderBudgetHaloUnsavedGuardTests.swift (mac finish pass on PR #6512): what the unsaved sheet costs the real Halo
// window. `two-comps` with a new composition (dirty, "Untitled") in the harness's window, made titled and closable
// so a close reaches the guard's delegate that `.unsavedChangesGuard` put on HaloWindow's root. One measured
// interaction: a close puts the sheet up, its buttons are `halo.close.*` and it names the project, and Cancel takes
// it down with the window still open and the project still dirty. The sheet is its own window, so Halo's window body
// runs at most twice (the key change and its end; target 0). The close and Cancel go through UnsavedSheetFixture's
// `close` and the button's action, never performClose or performClick, whose nested event loops end the test run.
// Nested in BodyCountSuites: it reads global counters. macOS only.
#if canImport(AppKit)
import AppKit
import HaloModel
import SuiteKernel
import SwiftUI
import Testing

@testable import HaloApp
@testable import SuiteUI

extension BodyCountSuites {
    @MainActor @Suite struct RenderBudgetHaloUnsavedGuardTests {
        @Test(.timeLimit(.minutes(2))) func closeAskAndCancelInTwoBodies() async throws {
            let model = HaloProject(services: .fake, document: try #require(HaloFixtures.project("two-comps")))
            model.newComposition()
            #expect(model.file.unsaved)
            let w = RenderBudgetWindow(HaloWindow(model: model))
            defer { w.close() }
            w.window.styleMask.formUnion([.titled, .closable])
            try await w.settle(untilStable: HaloWindowPlaybackTests.windowBodies)
            let guarded = await UnsavedSheetFixture.eventually { w.window.delegate is UnsavedGuardDelegate }
            try #require(guarded, "Halo's window has no unsaved guard on its delegate")
            let step = try await w.measure("halo unsaved guard: close, the sheet, Cancel", bodies: HaloWindowPlaybackTests.windowBodies) {
                try await w.ticks(1) { _ in UnsavedSheetFixture.close(w.window) }
                let up = await UnsavedSheetFixture.eventually { w.window.attachedSheet != nil }
                #expect(up, "a close of the dirty project put no sheet up")
                let alert = w.window.attachedSheet.flatMap { Self.texts(in: $0.contentView) } ?? []
                #expect(alert.contains(UnsavedPrompt.message(for: "Untitled")), "the sheet reads \(alert)")
                for answer in UnsavedPrompt.answers {
                    #expect(Self.button(answer, in: w.window) != nil, "the sheet has no \(UnsavedGuard.identifier(answer, prefix: "halo"))")
                }
                try await w.ticks(1) { _ in
                    if let cancel = Self.button(.cancel, in: w.window) { cancel.sendAction(cancel.action, to: cancel.target) }
                }
                let down = await UnsavedSheetFixture.eventually { w.window.attachedSheet == nil }
                #expect(down, "Cancel left the sheet up")
            }
            #expect(w.window.isVisible, "Cancel closed the window")
            #expect(model.file.unsaved, "Cancel saved or dropped the edit")
            expectBodies(step, atMost: 2, target: 0)
        }

        /// The sheet's `halo.close.<answer>` button, nil when no sheet shows it.
        static func button(_ answer: UnsavedPrompt.Answer, in window: NSWindow) -> NSButton? {
            let identifier = UnsavedGuard.identifier(answer, prefix: "halo")
            return views(in: window.attachedSheet?.contentView)
                .lazy.compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == identifier }
        }

        /// Every label's text under `root`.
        static func texts(in root: NSView?) -> [String] {
            views(in: root).compactMap { ($0 as? NSTextField)?.stringValue }
        }

        private static func views(in root: NSView?) -> [NSView] {
            var all: [NSView] = [], stack = root.map { [$0] } ?? []
            while let view = stack.popLast() {
                all.append(view)
                stack.append(contentsOf: view.subviews)
            }
            return all
        }
    }
}
#endif
