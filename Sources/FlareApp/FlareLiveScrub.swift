// FlareLiveScrub.swift: the window's box for an inspector value scrub under way (#6461). A TRANSFORM bar's values
// go to a FlarePropertyScrub copy here instead of the window's model, so a step re-runs only the views that read
// `shown` (the stage and the TRANSFORM rows), never the window, its menus, sidebar, timeline or other inspector rows.
// `.endScrub` lands the last value in the model, one change and one undo step, and drops the copy in the same turn,
// so the stage never draws the old model in between. The window owns one; views hosted alone pass none and show the
// model. Presentation state only.
import FlareModel
import Observation

@MainActor @Observable final class FlareLiveScrub {
    private var scrub: FlarePropertyScrub?

    /// The copy the stage and the TRANSFORM rows show while a scrub lasts; nil with none under way.
    var shown: FlareWorkspace? { scrub?.shown }

    /// One scrub value, on the copy (taken from `model` at the first value).
    func scrub(_ property: String, to value: Double, dragStart: Double, on model: FlareWorkspace) {
        var next = scrub ?? FlarePropertyScrub(on: model)
        scrub = nil  // one owner of the copy's storage, so the value doesn't copy the document
        next.scrub(property, to: value, dragStart: dragStart)
        scrub = next
    }

    /// The scrub's end: its last value lands in `model`, then the copy goes.
    func land(into model: inout FlareWorkspace) {
        guard let scrub else { return model.endPropertyScrub() }
        scrub.land(into: &model)
        self.scrub = nil
    }
}
