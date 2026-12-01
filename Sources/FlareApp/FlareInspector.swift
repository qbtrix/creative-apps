// FlareInspector.swift: Flare's inspector, a SegmentedTabs switch between
// Properties and Library; the beta hides Library with its symbol commands
// (no-placeholders NP-4), and a lone tab draws no switch. Properties (IT-4) shows refusals in the error color,
// the InspectorHeader from `model.inspectorSummary`, then SCENE with nothing
// selected, else TRANSFORM, FILL and TIMING (holding the `easing` editor),
// with the Shape tool's SHAPE section (`shape`) first while that tool is active;
// with no scene it says what to do. Library is FlareLibraryPanel. A tab click goes
// out as `.inspector(.showTab)`; the window keeps which tab shows. It only
// reads `model`. SuiteWindow doesn't scroll its inspector, so this one
// scrolls itself (as Halo's does): unscrolled, the easing editor stood taller
// than the 1024 x 768 runner's window and pushed the window, its sidebar rows
// and the timeline off the screen (#1841). Snapshots draw it unscrolled
// (ImageRenderer can't draw a ScrollView); its indicators are `.never`, so
// no legacy scroller shows up as an unlabelled button to the app audit.
import FlareModel
import SuiteUI
import SwiftUI

/// The inspector's tabs; the raw value is `.inspector(.showTab)`'s payload.
enum FlareInspectorTab: String, CaseIterable, Sendable {
    case properties, library

    /// The tabs the inspector offers: Library waits with Convert to Symbol (`FlareWorkspace.menuHidden`).
    static var shown: [FlareInspectorTab] {
        allCases.filter { $0 != .library || !FlareWorkspace.menuHidden.contains("library.convert-to-symbol") }
    }

    var title: String {
        switch self {
        case .properties: "Properties"
        case .library: "Library"
        }
    }
}

struct FlareInspector<Easing: View>: View {
    let model: FlareWorkspace
    let tab: FlareInspectorTab
    let perform: @MainActor (FlareIntent) -> Void
    /// The window's TRANSFORM scrub box; only the TRANSFORM rows read it.
    var liveScrub: FlareLiveScrub? = nil
    let easing: Easing
    /// The Shape tool's options, set by the window while that tool is active.
    var shape: FlareShapeOptions? = nil
    @Environment(\.suiteSnapshotRendering) private var snapshot

    var body: some View {
        if snapshot {
            content
        } else {
            ScrollView(.vertical) { content }
                .scrollIndicators(.never)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: SuiteSpacing.s) {
            if FlareInspectorTab.shown.count > 1 {
                SegmentedTabs(
                    "Inspector", tabs: FlareInspectorTab.shown.map { InspectorOption(id: $0, title: $0.title) },
                    selection: tab
                ) { perform(.inspector(.showTab($0.rawValue))) }
            }
            switch tab {
            case .properties: properties
            case .library: FlareLibraryPanel(model: model, perform: perform)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var properties: some View {
        ForEach(errors, id: \.self) { message in
            Label(message, systemImage: "exclamationmark.circle")
                .font(SuiteFont.caption)
                .foregroundStyle(SuiteColor.stateError)
                .padding(.horizontal, SuiteSpacing.m)
                .accessibilityIdentifier("flare.inspector.error")
        }
        if let shape { shape }
        if model.selectedScene != nil {
            let summary = model.inspectorSummary
            InspectorHeader(summary.title, facts: [
                InspectorFact("Kind", summary.kind), InspectorFact("Frame", "\(summary.frame)"),
                InspectorFact("Size", summary.size), InspectorFact("Keys", summary.keys.map { "\($0)" } ?? ""),
            ])
            .accessibilityIdentifier("flare.inspector.header")
            if summary.showsScene {
                FlareInspectorScene(model: model, perform: perform)
            } else {
                FlareInspectorGeometry(
                    rows: model.animatedProperties,
                    rowHelp: FlareWindow.inspectorHelp(.scrub(property: "", value: 0, dragStart: 0), in: model),
                    keyHelp: FlareWindow.inspectorHelp(.toggleKey(""), in: model), perform: perform, live: liveScrub)
                if let paint = model.paint {
                    FlareInspectorFill(
                        paint: paint, reasonFor: { FlareWindow.inspectorHelp($0, in: model) }, perform: perform,
                        keyState: { FlareGeometryRow.keyState(model.keyState(FlareWorkspace.PaintKey(rawValue: $0) ?? .fill)) },
                        keyHelp: { FlareWindow.inspectorHelp(.toggleKey($0), in: model) })
                }
                FlareInspectorTiming(easing: easing)
            }
        } else {
            let empty = model.inspectorEmptyText
            EmptyStateView(empty.title, systemImage: "film", message: empty.message)
        }
    }

    /// The refusals to show above the header: the last layer edit's, then paint's and the timeline's.
    private var errors: [String] {
        [model.layerError?.message, model.paintError, model.timelineError].compactMap { $0 }
    }
}
