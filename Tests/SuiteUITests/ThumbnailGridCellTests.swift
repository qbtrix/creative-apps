// ThumbnailGridCellTests.swift: ThumbnailGrid's per-cell surface for apps
// (#779): each cell reads as one accessibility element with `<prefix><id>`,
// the item's value and help, its reject and unreadable marks, and which
// cells are still loading; an AX
// press still selects through GridSelection; and `onVisibleChange` reports
// the cells on screen in display order. Read from a hosted window's
// accessibility tree, as KeyframeButtonTests does. macOS only.
import AppKit
import SuiteUI
import SwiftUI
import Testing

/// A cell waits (and pulses) only while it has no image and nothing is wrong with the file.
@Test func onlyACellWithoutAnImageIsLoading() {
    #expect(ThumbnailItem(id: 1, caption: "a.heic").isLoading)
    #expect(!ThumbnailItem(id: 1, image: Image(systemName: "photo"), caption: "a.heic").isLoading)
    #expect(!ThumbnailItem(id: 1, caption: "a.heic", isUnreadable: true).isLoading)
}

@Test func badgesAreNotDimmedUnlessAsked() {
    #expect(!ThumbnailBadges().dimmed)
    #expect(ThumbnailBadges(dimmed: true).dimmed)
}

/// One element per cell, so the id lands on the leaf (lesson 145), carrying
/// the value, the help, and a label that names each mark.
@MainActor @Test func eachCellReadsItsIdValueHelpAndMarks() {
    let items = [
        ThumbnailItem(id: "1", caption: "a.heic", accessibilityValue: "ready 3 stars", help: "a.heic, 256×171"),
        ThumbnailItem(id: "2", caption: "b.heic", badges: ThumbnailBadges(dimmed: true)),
        ThumbnailItem(id: "3", caption: "c.heic", help: "The file is missing.", isUnreadable: true),
    ]
    let window = host(ThumbnailGrid(
        items, cellSize: CGSize(width: 120, height: 90), selection: [], onSelectionChange: { _ in },
        cellIdentifierPrefix: "t.cell."), size: CGSize(width: 600, height: 300))
    defer { window.orderOut(nil) }
    let cells = axElements(in: window).filter { $0.id.hasPrefix("t.cell.") }
    #expect(cells.map(\.id) == ["t.cell.1", "t.cell.2", "t.cell.3"])
    #expect(cells.first?.value == "ready 3 stars")
    #expect(cells.first?.help == "a.heic, 256×171")
    #expect(cells.dropFirst().first?.label.contains("Rejected") == true)
    #expect(cells.dropFirst().first?.help == "b.heic")
    #expect(cells.last?.help == "The file is missing.")
    #expect(cells.last?.label.contains("Unreadable") == true)
}

/// A pick's mark reads "Picked", the menus' and the filter's word, never "Flagged" (#3688).
@MainActor @Test func aPickedCellsMarkReadsPicked() {
    let window = host(ThumbnailGrid(
        [ThumbnailItem(id: "1", caption: "a.heic", badges: ThumbnailBadges(isFlagged: true))],
        cellSize: CGSize(width: 120, height: 90), selection: [], onSelectionChange: { _ in },
        cellIdentifierPrefix: "t.cell."), size: CGSize(width: 300, height: 200))
    defer { window.orderOut(nil) }
    let cell = axElements(in: window).first { $0.id == "t.cell.1" }
    #expect(cell?.label.contains("Picked") == true)
    #expect(cell?.label.contains("Flagged") == false)
}

/// Without a prefix no cell carries an id; the caption stays the tooltip.
@MainActor @Test func cellsHaveNoIdWithoutAPrefix() {
    let window = host(ThumbnailGrid(
        [ThumbnailItem(id: "1", caption: "a.heic")], cellSize: CGSize(width: 120, height: 90), selection: [],
        onSelectionChange: { _ in }), size: CGSize(width: 300, height: 200))
    defer { window.orderOut(nil) }
    let cell = axElements(in: window).first { $0.label.contains("a.heic") }
    #expect(cell?.id == "")
    #expect(cell?.help == "a.heic")
}

/// The new parameters leave selection alone: pressing a cell selects it.
@MainActor @Test func pressingAnIdentifiedCellSelectsIt() {
    let picked = Picked()
    let window = host(ThumbnailGrid(
        (1...3).map { ThumbnailItem(id: "\($0)", caption: "\($0).heic") }, cellSize: CGSize(width: 120, height: 90),
        selection: [], onSelectionChange: { picked.selection = $0 }, cellIdentifierPrefix: "t.cell."),
        size: CGSize(width: 600, height: 300))
    defer { window.orderOut(nil) }
    let cell = axNodes(in: window).first { ($0.accessibilityIdentifier?() ?? nil) == "t.cell.2" }
    #expect(cell?.accessibilityPerformPress?() == true)
    spinUntil { picked.selection == ["2"] }
    #expect(picked.selection == ["2"])
}

/// A short window over many cells: the report is a display-order prefix of
/// the items, not all of them.
@MainActor @Test func visibleCellsAreReportedInDisplayOrder() {
    let picked = Picked()
    let order = (1...60).map { "\($0)" }
    let window = host(ThumbnailGrid(
        order.map { ThumbnailItem(id: $0, caption: "\($0).heic") }, cellSize: CGSize(width: 120, height: 90),
        selection: [], onSelectionChange: { _ in }, onVisibleChange: { picked.visible = $0 }),
        size: CGSize(width: 600, height: 300))
    defer { window.orderOut(nil) }
    spinUntil { !picked.visible.isEmpty }
    #expect(!picked.visible.isEmpty)
    #expect(picked.visible.count < order.count)
    #expect(picked.visible == Array(order.prefix(picked.visible.count)))
}

/// #3635: the cells stretch to fill each row with their images 8 pt apart
/// (each cell pads its image by 4 pt for the selection fill), inside the
/// grid's 12 pt padding. 600 pt wide with 120 pt images (128 pt cells) fits
/// four 144 pt cells across the 576 pt between the paddings.
@MainActor @Test func cellsFillTheRowWithAnEightPointGap() {
    let window = host(ThumbnailGrid(
        (1...4).map { ThumbnailItem(id: "\($0)", caption: "\($0).heic") }, cellSize: CGSize(width: 120, height: 90),
        selection: [], onSelectionChange: { _ in }, cellIdentifierPrefix: "t.cell."),
        size: CGSize(width: 600, height: 300))
    defer { window.orderOut(nil) }
    let left = window.convertToScreen(window.contentView?.frame ?? .zero).minX
    let images = cellFrames(in: window).map { $0.insetBy(dx: 4, dy: 4) }.sorted { $0.minX < $1.minX }
    #expect(images.count == 4)
    for (a, b) in zip(images, images.dropFirst()) { #expect(abs(b.minX - a.maxX - 8) <= 0.5, "gap \(b.minX - a.maxX)") }
    #expect(abs((images.first?.minX ?? 0) - left - 16) <= 0.5)
    #expect(abs((images.last?.maxX ?? 0) - left - 584) <= 0.5)
}

/// #3635: without captions a cell is just its image (aspect kept) and its
/// padding, and it still reads its file name.
@MainActor @Test func captionsAreOptional() {
    let window = host(ThumbnailGrid(
        (1...4).map { ThumbnailItem(id: "\($0)", caption: "\($0).heic") }, cellSize: CGSize(width: 120, height: 90),
        selection: [], onSelectionChange: { _ in }, cellIdentifierPrefix: "t.cell.", showsCaptions: false),
        size: CGSize(width: 600, height: 300))
    defer { window.orderOut(nil) }
    let cell = cellFrames(in: window).first ?? .zero
    #expect(abs(cell.height - ((cell.width - 8) * 3 / 4 + 8)) <= 0.5, "cell \(cell)")
    #expect(axElements(in: window).first { $0.id == "t.cell.1" }?.label.contains("1.heic") == true)
}

@MainActor private func cellFrames(in window: NSWindow) -> [CGRect] {
    axNodes(in: window)
        .filter { (($0.accessibilityIdentifier?() ?? nil) ?? "").hasPrefix("t.cell.") }
        .map { $0.accessibilityFrame?() ?? .zero }
}

@MainActor private final class Picked {
    var selection: Set<String> = []
    var visible: [String] = []
}

@MainActor private func host(_ view: some View, size: CGSize) -> NSWindow {
    let app = NSApplication.shared
    for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
        app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: attribute))
    }
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    window.orderFrontRegardless()
    spinUntil {
        axNodes(in: window).contains { (($0.accessibilityLabel?() ?? nil) ?? "").contains(".heic") }
    }
    return window
}

/// Every node under `element` in the accessibility tree, in tree order.
@MainActor private func axNodes(in element: Any) -> [AnyObject] {
    let node = element as AnyObject
    return [node] + ((node.accessibilityChildren?() ?? nil) ?? []).flatMap { axNodes(in: $0) }
}

@MainActor private func axElements(in element: Any) -> [(id: String, label: String, value: String?, help: String?)] {
    axNodes(in: element).map { node in
        let value: Any?? = node.accessibilityValue?()
        return ((node.accessibilityIdentifier?() ?? nil) ?? "", (node.accessibilityLabel?() ?? nil) ?? "",
                (value ?? nil) as? String, node.accessibilityHelp?() ?? nil)
    }
}
