// RenderBudgetDesignLayersKeysTests.swift: arrow keys in Design's Layers list
// with every frame of `crowd` (2,000 layers) open, the state the P3 journey
// (DesignPerfLayersJourneyTests, #4292) walks. A key moves the selection
// one row or opens one frame; only the rows it touches may run their bodies,
// not every open row (each key ran all 2,000 rows' bodies and deep-compared
// the workspace per row: about 0.9 s a key in debug, 10 s on the hosted
// runner with the journey's accessibility walk). `bodies` gates the count;
// `timing` waits on a Tests/perf-suites.txt line. Nested in BodyCountSuites:
// it reads global body counters. macOS only.
#if canImport(AppKit)
import AppKit
import DesignModel
import SwiftUI
import Testing

@testable import DesignApp
@testable import SuiteUI

extension BodyCountSuites {
    @MainActor @Suite struct RenderBudgetDesignLayersKeysTests {
        static let presses = 10

        @Test(.timeLimit(.minutes(3))) func bodies() async throws {
            #if DEBUG
            let (step, rows, moved) = try await Self.walk()
            #expect(moved, "Up Arrow never moved the Layers selection: \(step)")
            // A key changes two rows' highlight; a few more for the List's own refresh. Was 2,000 a key.
            #expect(rows <= 8 * Self.presses, "\(Self.presses) Up Arrows ran \(rows) layer row bodies (budget 8 a key): \(step)")
            #endif
        }

        @Test(.disabled("waits on a Tests/perf-suites.txt line"), .timeLimit(.minutes(3))) func timing() async throws {
            let (step, _, _) = try await Self.walk()
            // Real time: a key-repeat step fits one 120 Hz frame (docs/render-contract.md rule 3).
            expectP95(step, atMost: 16, target: 8.3)
        }

        /// `presses` Up Arrows on the Layers list of `crowd` with every frame open, Frame 1's Rectangle 1
        /// (the list's last row) selected first: the step, the layer row bodies it ran, and whether it moved.
        static func walk() async throws -> (step: RenderStep, rows: Int, moved: Bool) {
            var crowd = DesignFixtures.crowd
            for n in 1...40 { try crowd.setExpanded("node-\(50 * n - 49)", true) }
            crowd.selectItem("node-2")
            let w = RenderBudgetWindow(DesignWindow(seed: crowd), size: CGSize(width: 1024, height: 768), keyCapable: true)
            defer { w.close() }
            try await w.settle(1500)
            let list = try #require(await w.first(NSOutlineView.self), "no Layers outline")
            let bodies = { () -> Int? in DesignWindow.bodyRuns }
            try await w.settle(untilStable: bodies)
            try #require(w.window.makeFirstResponder(list), "the Layers list took no focus")
            let (rows, before) = (DesignLayerRow.bodyRuns, list.selectedRowIndexes)
            let step = try await w.measure("design layers Up Arrow x \(presses), crowd open", bodies: bodies) {
                try await w.ticks(presses) { _ in press(NSUpArrowFunctionKey, code: 126, in: w.window) }
            }
            let ran = DesignLayerRow.bodyRuns - rows
            print("RENDER-BUDGET design layers keys: \(ran) layer row bodies")
            return (step, ran, list.selectedRow >= 0 && list.selectedRowIndexes != before)
        }

        /// A key-down and key-up of the function key `key` sent through `window` to its first responder.
        static func press(_ key: Int, code: UInt16, in window: NSWindow) {
            let characters = String(Character(UnicodeScalar(UInt16(key)) ?? " "))
            for kind in [NSEvent.EventType.keyDown, .keyUp] {
                guard let event = NSEvent.keyEvent(
                    with: kind, location: .zero, modifierFlags: [.numericPad, .function],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
                else { Issue.record("no \(kind) event"); return }
                window.sendEvent(event)
            }
        }
    }
}
#endif
