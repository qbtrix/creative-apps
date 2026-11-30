// SnapCandidateScaleTests.swift: `Snapping.candidates` stays linear in the
// layer count (#6373 box 3d). A drag's snap setup used to walk the tree from
// the root once per candidate (`ancestors(of:)` and `isEffectivelyHidden`),
// so 500 layers cost 147 ms at gesture start. On 100,000 siblings that walk
// is about 10^10 id compares, far past the minute limit; one pass over the
// tree is done in well under a second, even in a debug build.
import Testing
import SuiteKernel

@Suite(.timeLimit(.minutes(1))) struct SnapCandidateScaleTests {
    struct Plain: LayerPayload { var holdsChildren: Bool { false } }

    @Test func candidatesOnAHundredThousandSiblingsIsOnePass() {
        let count = 100_000
        let tree = LayerTree((0..<count).map { LayerNode(id: "n\($0)", name: "N", payload: Plain()) })
        let page = Rect(minX: 0, minY: 0, maxX: 1440, maxY: 1024)
        let found = Snapping.candidates(in: tree, moving: ["n\(count - 1)"], drawingInto: nil, page: page,
                                        frame: { _ in page })
        #expect(found.count == count)  // every other sibling, then the page
        #expect(found.last?.id == nil)
    }
}
