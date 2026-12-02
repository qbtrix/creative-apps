// FlarePropertyScrubTests.swift: an inspector scrub on FlarePropertyScrub's copy (#6461). The values change the
// copy only; landing gives the workspace the same document and the same one undo step as sending every value to it.
import FlareCore
import FlareModel
import Testing

private func ballSelected() throws -> FlareWorkspace {
    var workspace = FlareWorkspace(services: .built)
    workspace.newSampleAnimation()
    #expect(!workspace.propertyLayerIDs.isEmpty, "the sample selects no layer")
    return workspace
}

private func rotation(_ workspace: FlareWorkspace) -> Double? {
    workspace.animatedProperties.first { $0.name == "rotation" }?.value
}

@Test func scrubValuesChangeTheCopyOnly() throws {
    let workspace = try ballSelected()
    let start = rotation(workspace) ?? 0
    var scrub = FlarePropertyScrub(on: workspace)
    for value in stride(from: 1.0, through: 25, by: 1) { scrub.scrub("rotation", to: start + value, dragStart: start) }
    #expect(rotation(scrub.shown) == start + 25)
    #expect(rotation(workspace) == start, "a scrub value reached the workspace before the end")
}

@Test func landingMatchesEveryValueSentToTheWorkspace() throws {
    var direct = try ballSelected()
    let start = rotation(direct) ?? 0
    var scrub = FlarePropertyScrub(on: direct)
    var landed = direct
    for value in stride(from: 1.0, through: 25, by: 1) {
        direct.setProperty("rotation", to: start + value, dragStart: start)
        scrub.scrub("rotation", to: start + value, dragStart: start)
    }
    direct.endPropertyScrub()
    scrub.land(into: &landed)
    #expect(rotation(landed) == start + 25)
    #expect(landed.document == direct.document)
    #expect(landed.undoName == direct.undoName && landed.canUndo)
    landed.undo()
    #expect(rotation(landed) == start, "the scrub took more than one undo step")
}

@Test func landingWithNoValueOnlyEndsTheScrub() throws {
    var workspace = try ballSelected()
    let before = workspace.document
    FlarePropertyScrub(on: workspace).land(into: &workspace)
    #expect(workspace.document == before)
}
