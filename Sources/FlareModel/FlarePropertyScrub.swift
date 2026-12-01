// FlarePropertyScrub.swift: an inspector value scrub under way, kept out of the window's state (#6461,
// docs/engineering/swiftui-rules.md rule 1), as FlareLiveDrag keeps a stage drag. Every write to the window's
// FlareWorkspace re-runs and lays out the whole window, so each scrub value goes to a copy here (`scrub`, the
// workspace's own `setProperty`), which only the stage and the TRANSFORM rows show. `land(into:)` sends the last value
// to the workspace, then `endPropertyScrub`: a scrub's values share one coalesced step, so the last one gives the same
// document and the same one undo step as all of them did. Value type; the window holds it in a box only those two
// views read (FlareLiveScrub).
import FlareCore

/// A scrub's values on a copy of the workspace taken at its first value.
public struct FlarePropertyScrub: Sendable, Equatable {
    /// One scrub value: the property, the value and the value the scrub started from.
    public struct Value: Sendable, Equatable {
        public var property: String, value: Double, dragStart: Double
    }

    /// The copy with every value so far applied; never handed back to the window.
    public private(set) var shown: FlareWorkspace
    /// The latest value, for the workspace at the end; nil before the first.
    public private(set) var last: Value?

    public init(on workspace: FlareWorkspace) { shown = workspace }

    /// One scrub value, on the copy only.
    public mutating func scrub(_ property: String, to value: Double, dragStart: Double) {
        shown.setProperty(property, to: value, dragStart: dragStart)
        last = Value(property: property, value: value, dragStart: dragStart)
    }

    /// The scrub's end: the last value on `workspace`, then the end of the scrub, one change and one undo step.
    public func land(into workspace: inout FlareWorkspace) {
        if let last { workspace.setProperty(last.property, to: last.value, dragStart: last.dragStart) }
        workspace.endPropertyScrub()
    }
}
