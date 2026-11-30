// Snapping.swift: the snap contract (editor-kernel EK-29 stub, EK-18 body).
// A drag snaps to candidate frames: the lines it lines up with (SnapLines,
// snapping SN-2), the even gaps it makes (SnapGaps, snapping SN-3), and the
// offset order lines, then gaps, then whole points. `SnapGuides` is what the
// canvas draws for one drag (SuiteUI's `SnapGuideMarks`) and its `summary`
// the words its accessibility value reads.
//
// `Snapping.candidates(in:moving:drawingInto:page:frame:)` walks EK-2's
// `LayerTree`: the siblings of each moving id (or the children of the frame
// drawn into), their parent frames and the page; hidden layers and the
// moving subtree skipped, locked ones kept.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// One alignment line a drag snapped to: on `axis` at `at`, drawn from
/// `from` to `to` along the other axis.
public struct SnapLine: Hashable, Sendable {
    /// Which coordinate a line fixes: `.x` is a vertical line, `.y` a horizontal one.
    public enum Axis: Hashable, Sendable {
        /// A vertical line at an x.
        case x
        /// A horizontal line at a y.
        case y
    }

    /// The axis the line fixes, its coordinate there, and where the drawn
    /// line starts and ends on the other axis.
    public var axis: Axis, at: Double, from: Double, to: Double

    /// A line on `axis` at `at`, drawn from `from` to `to`.
    public init(axis: Axis, at: Double, from: Double, to: Double) {
        (self.axis, self.at, self.from, self.to) = (axis, at, from, to)
    }
}

/// One gap a drag made or matched: along `axis` from `from` to `to`, its
/// mark drawn at `across` on the other axis; `isSpacing` marks a gap that
/// matches its neighbours' spacing.
public struct SnapGap: Hashable, Sendable {
    /// The axis the gap runs along.
    public var axis: SnapLine.Axis
    /// Where the gap starts and ends on `axis`, and where its mark sits across it.
    public var from: Double, to: Double, across: Double
    /// True when the gap matches its neighbours' spacing.
    public var isSpacing: Bool

    /// A gap along `axis` from `from` to `to`, drawn at `across`.
    public init(axis: SnapLine.Axis, from: Double, to: Double, across: Double, isSpacing: Bool) {
        (self.axis, self.from, self.to, self.across, self.isSpacing) = (axis, from, to, across, isSpacing)
    }

    /// The gap's length in whole points, the number its label shows (0 when
    /// the ends are not finite).
    public var length: Int { Snapping.whole(to - from) }
}

/// The guides one drag shows: its lines and its gaps.
public struct SnapGuides: Hashable, Sendable {
    /// The alignment lines, then the gaps and spacing matches.
    public var lines: [SnapLine], gaps: [SnapGap]

    /// Guides from their lines and gaps (default none).
    public init(lines: [SnapLine] = [], gaps: [SnapGap] = []) {
        (self.lines, self.gaps) = (lines, gaps)
    }

    /// No guides.
    public static let empty = SnapGuides()

    /// The fixture the gallery's guide page draws: a vertical line at x 300
    /// between two boxes, a 100-point gap and a 100-point spacing match.
    public static let fake = SnapGuides(
        lines: [SnapLine(axis: .x, at: 300, from: 100, to: 400)],
        gaps: [SnapGap(axis: .x, from: 200, to: 300, across: 150, isSpacing: false),
               SnapGap(axis: .x, from: 300, to: 400, across: 250, isSpacing: true)])

    /// The guides in words, comma separated: "x 300" for a line, "gap x 100"
    /// for a gap, "spacing x 100" for a spacing match; `fake` reads
    /// "x 300, gap x 100, spacing x 100". EK-18 gives it its mutation.
    public var summary: String {
        let lineWords = lines.map { "\($0.axis) \(Snapping.whole($0.at))" }
        let gapWords = gaps.map { "\($0.isSpacing ? "spacing" : "gap") \($0.axis) \($0.length)" }
        return (lineWords + gapWords).joined(separator: ", ")
    }
}

/// One frame a drag can snap to: the layer's `id` (nil for the page) and its
/// frame in document space.
public struct SnapCandidate: Hashable, Sendable {
    /// The layer the frame belongs to (nil for the page), and the frame.
    public var id: String?, frame: Rect

    /// A candidate frame, belonging to layer `id` (nil for the page).
    public init(id: String?, frame: Rect) {
        (self.id, self.frame) = (id, frame)
    }
}

/// The snap rules every app shares.
public enum Snapping {
    /// The frames a drag of `moving` in `tree` can snap to: the siblings of
    /// each moving id and the frame they sit in, or, for a layer being drawn
    /// into `parent`, that frame's children and the frame itself; then the
    /// page (id nil) once, last. Effectively hidden layers and the moving
    /// layers with everything below them are skipped; locked ones are kept.
    /// `frame` gives each layer's frame in document space. Unknown ids name
    /// nothing; each layer is listed once, in the order first met.
    public static func candidates<P: LayerPayload>(in tree: LayerTree<P>, moving: [String], drawingInto parent: String?,
                                                   page: Rect, frame: (LayerNode<P>) -> Rect) -> [SnapCandidate] {
        // One pass over the tree for each layer's parent, hidden cascade and moving cascade, so
        // the scan below is linear in the layer count; a walk from the root per candidate was
        // quadratic (#6373 box 3d). The first node met keeps an id, as `node(_:)` finds it.
        let movingIDs = Set(moving)
        var nodes: [String: LayerNode<P>] = [:], parents: [String: String] = [:]
        var hidden: Set<String> = [], underMoving: Set<String> = []
        func index(_ level: [LayerNode<P>], parent: String?, hiddenAbove: Bool, movingAbove: Bool) {
            for node in level {
                let isHidden = hiddenAbove || node.isHidden, isMoving = movingAbove || movingIDs.contains(node.id)
                if nodes[node.id] == nil {
                    nodes[node.id] = node
                    if let parent { parents[node.id] = parent }
                    if isHidden { hidden.insert(node.id) }
                    if isMoving { underMoving.insert(node.id) }
                }
                index(node.children, parent: node.id, hiddenAbove: isHidden, movingAbove: isMoving)
            }
        }
        index(tree.roots, parent: nil, hiddenAbove: false, movingAbove: false)
        var scopes: [String?] = []
        for id in moving where nodes[id] != nil {
            let scope = parents[id]
            if !scopes.contains(scope) { scopes.append(scope) }
        }
        if let parent, nodes[parent] != nil, !scopes.contains(parent) { scopes.append(parent) }
        var seen: Set<String> = []
        var out: [SnapCandidate] = []
        func consider(_ node: LayerNode<P>) {
            guard !seen.contains(node.id), !hidden.contains(node.id), !underMoving.contains(node.id) else { return }
            seen.insert(node.id)
            out.append(SnapCandidate(id: node.id, frame: frame(node)))
        }
        for scope in scopes {
            guard let scope else {
                tree.roots.forEach(consider)
                continue
            }
            guard let container = nodes[scope] else { continue }
            container.children.forEach(consider)
            consider(container)
        }
        out.append(SnapCandidate(id: nil, frame: page))
        return out
    }

    /// The offset a drag moves by: the lines' offset when there is one, else
    /// the gaps', else the whole-point rounding.
    public static func offset(lines: Double?, gaps: Double?, wholePoints: Double) -> Double {
        lines ?? gaps ?? wholePoints
    }

    /// `value` rounded to whole points; 0 when it is not finite or too large
    /// for an `Int`, so a label never traps.
    static func whole(_ value: Double) -> Int {
        let rounded = value.rounded()
        guard rounded.isFinite, abs(rounded) < 1e15 else { return 0 }
        return Int(rounded)
    }
}
