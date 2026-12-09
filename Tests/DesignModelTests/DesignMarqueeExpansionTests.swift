// DesignMarqueeExpansionTests.swift: a marquee inside a nested frame opens the Layers rows of
// that frame and every frame around it, so its picks' rows show, and leaves other rows alone.
// Runs on Linux and macOS.
import DesignModel
import Testing

@Test func aMarqueeInANestedFrameOpensItsRowAndItsAncestors() throws {
    var workspace = DesignWorkspace()
    workspace.newFile()
    let inner = try workspace.addNode(.frame, frame: DesignRect(x: 100, y: 100, width: 300, height: 300), in: "node-1")
    let shape = try workspace.addNode(.rectangle, frame: DesignRect(x: 150, y: 150, width: 40, height: 40), in: inner)
    let aside = try workspace.addNode(.group, frame: DesignRect(x: 500, y: 500, width: 10, height: 10), in: "node-1")
    try workspace.addNode(.text, frame: DesignRect(x: 500, y: 500, width: 10, height: 10), in: aside)
    workspace.deselect()
    for id in [aside, inner, "node-1"] { try workspace.setExpanded(id, false) }
    #expect(workspace.hitTest(DesignPoint(x: 120, y: 120)) == inner)
    workspace.drag(from: DesignPoint(x: 120, y: 120), to: DesignPoint(x: 160, y: 160))
    workspace.drag(from: DesignPoint(x: 120, y: 120), to: DesignPoint(x: 200, y: 200))
    #expect(workspace.selectedNodeIDs == [shape])
    #expect(workspace.isExpanded("node-1") && workspace.isExpanded(inner))
    #expect(!workspace.isExpanded(aside))
    workspace.endDrag()
    #expect(workspace.layerRows.map(\.id).contains(shape))
}

// A live marquee reads only its frame's children for the selection's marks and badge: the same layers,
// in the same order and with the same box, as the whole-page walk.
@Test func aLiveMarqueeShowsTheSameSelectionAsTheWholePageWalk() throws {
    var workspace = DesignWorkspace()
    workspace.newFile()
    let inner = try workspace.addNode(.frame, frame: DesignRect(x: 100, y: 100, width: 300, height: 300), in: "node-1")
    let a = try workspace.addNode(.rectangle, frame: DesignRect(x: 150, y: 150, width: 40, height: 40), in: inner)
    let b = try workspace.addNode(.rectangle, frame: DesignRect(x: 200, y: 210, width: 30, height: 20), in: inner)
    workspace.deselect()
    workspace.drag(from: DesignPoint(x: 120, y: 120), to: DesignPoint(x: 160, y: 160))
    workspace.drag(from: DesignPoint(x: 120, y: 120), to: DesignPoint(x: 250, y: 250))
    let page = try #require(workspace.selectedPage)
    #expect(workspace.marquee != nil && Set(workspace.selectedNodeIDs) == [a, b])
    let live = workspace.shownSelection(on: page)
    #expect(live.map(\.id) == page.shownNodes(Set(workspace.selectedNodeIDs)).map(\.id))
    #expect(live.map(\.id) == [a, b])
    #expect(workspace.selectionBounds == DesignRect(x: 150, y: 150, width: 80, height: 80))
    workspace.endDrag()
    #expect(workspace.shownSelection(on: page).map(\.id) == [a, b])
}
