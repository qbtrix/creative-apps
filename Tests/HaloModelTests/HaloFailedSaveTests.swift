// HaloFailedSaveTests.swift (adopt-kernel-unsaved-prompt UP-12): what Halo's status bar shows with SuiteUI's
// EditorSaveStatus after a save fails. `failedSaveReason` is the kernel session's failure: the save's message while
// the work is still unsaved, nil before any failure, after a save lands, and for a failed open (the project as it
// was, nothing unsaved). Runs on Linux and macOS.
@testable import HaloModel
import Testing

@Test func aFailedSaveGivesItsReasonUntilASaveLands() {
    var project = HaloProject(services: .fake)
    project.newComposition()
    #expect(project.failedSaveReason == nil, "an edit with no failed save read as failed")
    project.didFailSave("The disk is full.")
    #expect(project.failedSaveReason == "The disk is full.")
    #expect(project.saveStatus == "Not saved")
    project.didSave(name: "Spot", path: "/tmp/HaloFailedSaveTests/Spot.halo")
    #expect(project.failedSaveReason == nil, "a landed save still read as failed")
}

@Test func aFailedOpenIsNotAFailedSave() {
    var project = HaloProject(services: .fake)
    project.file.error = "Spot.halo isn't a Halo project."
    #expect(project.failedSaveReason == nil, "a failed open showed as a failed save")
}
