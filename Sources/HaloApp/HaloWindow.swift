// HaloWindow.swift: Halo's window and command router. It is SuiteWindow with
// the sidebar's Compositions and AI tabs (SuiteUI AgentSidebarTabs; the AI
// tab's routes are HaloWindow+Agent.swift), HaloViewer as content and
// HaloCompositionInspector (settings and layers) in the inspector, a column
// `inspectorWidth` wide whatever it shows. Every
// action a view, a menu or a key takes is a HaloCommand sent to
// `perform(_:)`, which routes it by area to one HaloWindow+<Area>.swift file
// (composition to +Viewer, history to +Edit, files to +File, the rest to the
// file of their name); a feature fills its own area file and never this one.
// Each area file also has a `<area>Scene(_:)` hook, applied here in a fixed
// order, where it attaches its sheets, alerts, importers and launch tasks.
// A dialog an area's route asks for is the one `request`; that area's hook
// presents it and sets it back to nil. New Composition opens
// NewCompositionSheet; a refused rename keeps the sidebar row's field open
// with the typed name and HaloProject's reason under it. The window publishes `perform` as the `haloPerform`
// focused value and its project as `haloProject` (the menus read titles and
// availability from it), opens on HaloLaunch's project and, under
// `-HaloControlsProbe`, publishes the `halo.controls` JSON
// (HaloControls.swift). A viewer drag or inspector scrub shows through its
// `live` HaloLiveEdit and reaches `perform` once, at its end; RefreshLinkHandoff
// hands `live` the `haloRefreshLink` its scrubs pace on, so this body never
// reads that closure (SwiftUI can't compare closures, so every environment
// change, such as a sheet opening, would re-run the window). The toolbar's New Composition… is `halo.composition.new`.
// Unsaved changes: SuiteUI's `.unsavedChangesGuard` sits on the root with Halo's hooks (`unsavedHooks`, buttons
// `halo.close.*`), so a close of a dirty project (File > Close, ⌘W, the close button) asks Save, Don't Save or
// Cancel first; Open asks the same through `UnsavedGuard.proceed` (HaloWindow+File.swift). Views only read
// HaloProject and call its methods; all
// state lives in HaloModel (scripts/ci checks this).
import AppKit
import HaloModel
import SuiteShell
import SuiteUI
import SwiftUI

extension FocusedValues {
    /// Sends a command to the focused Halo window; nil with no Halo window.
    @Entry var haloPerform: (@MainActor (HaloCommand) -> Void)?
}

struct HaloWindow: View, BodyCounted {
    @State var model = HaloLaunch.project
    @State var showsNewComposition = false
    /// The dialog an area's route asked for; its area's hook shows it and sets it back to nil.
    @State var request: HaloWindowRequest?
    /// The drag in progress, which the viewer draws without re-running this body (HaloLiveEdit.swift).
    @State var live = HaloLiveEdit()
    /// The viewer's shape tool: on, its drag's draft, and its draw (HaloShapeTool.swift).
    @State var shapes = HaloShapeDrawing()

    /// The inspector column: the token's ideal as its minimum and ideal, so
    /// its width never follows its content (#4313) and the TEXT color row
    /// keeps its "Color" label (#4314; at the 200 pt minimum it showed a
    /// sliver of the C). The window's minimum and launch widths are unchanged.
    static let inspectorWidth = SuiteSize.inspectorWidth.ideal

    #if DEBUG
    @Environment(\.bodyTally) private var bodyTally
    /// The project the last body ran on, for the hosted-window tests to read back.
    static var shownProject: HaloProject?
    #endif

    var body: some View {
        #if DEBUG
        let _ = bodyTally.ran(Self.self)
        let _ = Self.shownProject = model
        #endif
        let newComposition = ToolbarAction("New Composition…", systemImage: "plus", identifier: "halo.composition.new") {
            perform(.newComposition)
        }
        scenes(
            SuiteWindow(title: fileWindowTitle, actions: [newComposition], inspectorWidth: Self.inspectorWidth) {
                AgentSidebarTabs("Compositions", id: HaloProject.sidebarTabsControl, work: { model.agentWork }) {
                    SuiteSidebarList(
                        sections: [SidebarSection(
                            id: "compositions", title: "Compositions",
                            items: model.compositions.map { SidebarItem(id: $0.id, title: $0.name, systemImage: "rectangle.stack") },
                            addAction: newComposition)],
                        selection: model.selectedCompositionID,
                        onSelect: { perform(.selectComposition($0)) },
                        // A refused name keeps the row's field open with its reason under it (#139).
                        onRename: { id, name in
                            perform(.renameComposition(id, name))
                            return model.renameRefusal(id)
                        })
                } ai: {
                    // Halo layers can't hide yet, so the list has no eye.
                    AgentActivityList(requests: model.agentRequests, layerNames: model.layerNamesByID, hidden: [],
                                      showsEye: false, work: model.agentWork, onAction: agentPerform)
                }
            } content: {
                HaloViewer(model: model, perform: perform, onShapeIntent: { intent in
                    shapes.isOn = true
                    takePlayback()
                    model.runShape(intent)
                })
            } inspector: {
                Group {
                    if model.selectedComposition != nil {
                        HaloCompositionInspector(
                            model: model, perform: perform,
                            runFill: {
                                takePlayback()
                                model.runFill($0)
                            },
                            runStroke: {
                                takePlayback()
                                model.runStroke($0)
                            })
                    } else {
                        EmptyStateView(
                            "No Selection", systemImage: "rectangle.stack", message: "Select a composition to see its settings.")
                    }
                }
                // The column's width, never its content's: a keyed, eased pick widened it 5 pt (#4313).
                .frame(minWidth: .zero, idealWidth: Self.inspectorWidth - 2 * SuiteSpacing.m, maxWidth: .infinity, alignment: .top)
            }
            .sheet(isPresented: $showsNewComposition) {
                NewCompositionSheet(
                    settings: model.suggestedSettings, state: HaloMenuState(project: model),
                    onCreate: { settings in if model.newComposition(settings) { showsNewComposition = false } },
                    onCancel: { showsNewComposition = false })
            })
        .environment(\.haloLiveEdit, live)
        .onAppear { live.current = { model } }
        .modifier(RefreshLinkHandoff(live: live))
        .suiteLiveWindow(HaloLive.front, read: { HaloHeadless(workspace: model) }, write: { model.landLive($0.workspace) })
        .focusedSceneValue(\.haloPerform, perform)
        .focusedSceneValue(\.haloProject, model)
        .unsavedChangesGuard(Self.unsavedHooks(model: { model }, saving: { request == .saveAs }, perform: perform))
        .haloControlsProbe(HaloLaunch.current.controlsProbe)
    }

    /// The unsaved guard's hooks for a window (`halo.close.*`): the name is the project's ("Untitled" before
    /// its first save, nil with no composition and no file), the dirty state the project's DocumentSession, and
    /// Save runs File > Save, waits while `saving` says its Save panel is up (an untitled project), and lands
    /// only when the project then reads clean, so a cancelled panel keeps the window.
    // view-static: main-actor
    static func unsavedHooks(
        model: @escaping @MainActor () -> HaloProject, saving: @escaping @MainActor () -> Bool,
        perform: @escaping @MainActor (HaloCommand) -> Void
    ) -> UnsavedHooks {
        UnsavedHooks(
            idPrefix: "halo",
            documentName: {
                let project = model()
                if project.compositions.isEmpty, project.file.path == nil { return nil }
                return project.file.name ?? "Untitled"
            },
            isDirty: { model().file.unsaved },
            save: {
                perform(.save)
                while saving() {
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
                }
                return !model().file.unsaved
            })
    }

    /// Does `command` through its area's file. A command its area hasn't
    /// built does nothing there; menus and controls disable it with
    /// `model.unavailableHelp(for:)` as help.
    func perform(_ command: HaloCommand) {
        switch command {
        case .tick, .scrub: break
        default: takePlayback()
        }
        switch command.area {
        case .composition: viewerPerform(command)
        case .playback: playbackPerform(command)
        case .keys: keysPerform(command)
        case .layers: layersPerform(command)
        case .history: editPerform(command)
        case .files: filePerform(command)
        case .easing: easingPerform(command)
        case .render: renderPerform(command)
        case .text: textPerform(command)
        }
    }

    /// Every area's hook over `content`, in a fixed order.
    private func scenes(_ content: some View) -> some View {
        stylingScene(historyScene(textScene(renderScene(easingScene(fileScene(editScene(layersScene(keysScene(playbackScene(viewerScene(content)))))))))))
    }
}

/// Hands the window's `haloRefreshLink` to `live` once it appears. Only this
/// modifier's body reads the closure, so an environment change re-runs it, not
/// HaloWindow's body (RenderBudgetHaloRenderTests' open Render… budget).
private struct RefreshLinkHandoff: ViewModifier {
    let live: HaloLiveEdit
    @Environment(\.haloRefreshLink) private var makeLink

    func body(content: Content) -> some View {
        content.onAppear { live.makeLink = makeLink }
    }
}
