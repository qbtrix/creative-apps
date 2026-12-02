// DesignLayersDropTargetTests.swift: the drop targets under Design's layer rows
// (DesignLayersPanel) tile the list with no dead band between rows (#3667). Each
// row's .onDrop target is the row's own view, so if the list pads its cells, a
// drag released over that padding lands on no row: no insertion line, no move.
// Hosts the panel in a real window and measures the AppKit views that registered
// for drops. macOS only.
import AppKit
import DesignModel
import SwiftUI
import Testing
@testable import DesignApp

@MainActor @Suite struct DesignLayersDropTargetTests {
    @Test func rowDropTargetsLeaveNoGap() throws {
        var model = DesignFixtures.cards
        try model.setExpanded("node-1", true)
        let host = NSHostingView(rootView: DesignLayersPanel(model: model, perform: { _ in }).frame(width: 260, height: 500))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 260, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        for _ in 0..<5 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.layoutSubtreeIfNeeded()
        }
        var targets: [CGRect] = []
        func walk(_ view: NSView) {
            if view.registeredDraggedTypes.contains(where: { $0.rawValue == "public.item" }) {
                targets.append(view.convert(view.bounds, to: nil))
            }
            view.subviews.forEach(walk)
        }
        walk(host)
        let rows = targets.sorted { $0.minY < $1.minY }
        #expect(rows.count >= 4, "expected the expanded tree's rows to register drop targets")
        for (lower, upper) in zip(rows, rows.dropFirst()) {
            #expect(abs(upper.minY - lower.maxY) < 1, "dead band between layer rows: \(lower) then \(upper)")
        }
    }
}
