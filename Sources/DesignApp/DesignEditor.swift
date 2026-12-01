// DesignEditor.swift: what a Design window shows, laid out on SuiteUI's
// SuiteWindow: the title (the file's name, "Untitled" for an open file with
// none, else "Design"), the toolbar's nine commands (DesignToolbarItem: New,
// Open and Save beside the title; Undo, Redo, History and the zoom commands
// trailing, History toggling the window's panel, DesignHistoryArea),
// the sidebar's Layers and AI tabs (DesignSidebarTabs), the canvas in
// EditorDetail with the floating tool palette over its leading edge while a
// file is open, the timeline slot (DesignTimeline) sliding in under it once the
// document has keys, and the status line under that (zoom while a file is open, "Page 1440 × 1024 pt", the last
// message, "2 Layers" with a selection, the save state's slot
// (DesignSaveStatus), the active tool), and Properties (DesignInspector) in the
// inspector. Values in, intents out: it reads the workspace and sends every
// action to `perform`, so the same view draws the live window and the
// snapshots. A command that can't act now is disabled with a tooltip saying
// why, and every toolbar command is also in the menu bar (DesignCommands).
// Undo and Redo carry `design.bar.undo` / `design.bar.redo`: their titles name
// the edit, so the identifier is what stays put for the UI journeys and the
// app audit. Every toolbar item (through ToolbarAction.identifier), each tool
// in the floating tool box (`design.tool.*`) and the status line's note,
// selection count and tool carry their DesignControlID and list themselves in
// `suite.controls` (.suiteControl), which DesignWindow's `.suiteProbes()`
// publishes. The note keeps to one line, cut in the middle, and shows its
// whole text as help. The window's edited dot follows `model.isDirty`
// (`.suiteDocumentEdited`). An open marks `open-command` (when it began) and `progress-shown` (its
// "Opening…" note showing) on `design.open` in `suite.perf`, and `open-landed` once the file shows
// (P4, QB-L9). A file landing in an empty window lands in four run-loop passes
// (`landed`): the title, toolbar and status line, then the canvas, then the
// sidebar, then the inspector and tool box, each part keeping its empty state
// until its pass, so no pass holds the main thread over 2 refreshes (QB-L12,
// #6306). In debug builds `bodyRuns` counts its body's runs, so
// DesignWindowDragTests can prove a canvas drag leaves the editor still.
import DesignModel
import SuiteUI
import SwiftUI

struct DesignEditor: View, BodyCounted {
    let model: DesignWorkspace
    var documentName: String?
    /// When the window's last open began (uptime), marked as `open-command` beside `progress-shown`.
    var openBegan: Double?
    var note: String?
    var zoom = 1.0
    var onViewport: @MainActor (CGSize) -> Void = { _ in }
    var onZoom: @MainActor (Double) -> Void = { _ in }
    var perform: DesignPerform = { _ in }
    /// The window's History panel, which the History button toggles.
    @Environment(\.designHistory) private var history
    @Environment(\.suiteReduceMotion) private var reduceMotion
    /// The window's frame probe: an open marks its progress and landing on `design.open` (files-history P4, QB-L9).
    @Environment(\.suiteProbeRecorder) private var recorder
    /// How far a file landing in an empty window has come: 0 shows its title, toolbar and status, 1 its
    /// canvas, 2 its sidebar, 3 its inspector and tool box. Each is its own run-loop pass (QB-L12, #6306).
    @State private var landed: Int

    init(
        model: DesignWorkspace, documentName: String? = nil, openBegan: Double? = nil, note: String? = nil,
        zoom: Double = 1.0, onViewport: @escaping @MainActor (CGSize) -> Void = { _ in },
        onZoom: @escaping @MainActor (Double) -> Void = { _ in }, perform: @escaping DesignPerform = { _ in }
    ) {
        (self.model, self.documentName, self.openBegan, self.note, self.zoom) = (model, documentName, openBegan, note, zoom)
        (self.onViewport, self.onZoom, self.perform) = (onViewport, onZoom, perform)
        _landed = State(initialValue: model.isOpen ? 3 : 0)
    }

    /// The inspector and tool box show the open file's contents.
    private var showsPanels: Bool { model.isOpen && landed >= 3 }
    private static let empty = DesignWorkspace()
    /// `model` once the landing reaches `stage`, an empty workspace (its part's empty state) before.
    private func staged(_ stage: Int) -> DesignWorkspace { landed >= stage ? model : Self.empty }

    /// The inspector column's width: the editor's panel and its inset on both sides.
    static let inspectorWidth = SuiteSize.editorPanelWidth + 2 * SuiteSpacing.m
    /// The narrowest window: the sidebar's pane at its ideal, the canvas's minimum and the inspector
    /// column, so the canvas keeps 440 pt at the floor (#3080; blueprint design.md 7.3 rule 1).
    static let windowMinimumWidth =
        SuiteSize.windowMinimumWidth(inspectorWidth: inspectorWidth) + SuiteSize.sidebarMargin

    /// The commands beside the title, then the trailing ones, in toolbar order.
    private static let documentItems: [DesignToolbarItem] = [.newFile, .open, .save]
    private static let trailingItems: [DesignToolbarItem] = [.undo, .redo, .history, .zoomOut, .fit, .zoomIn]

    #if DEBUG
    @Environment(\.bodyTally) private var bodyTally
    #endif

    var body: some View {
        #if DEBUG
        let _ = bodyTally.ran(Self.self)
        #endif
        SuiteWindow(
            title: documentName ?? (model.isOpen ? "Untitled" : "Design"),
            // The save state's place; it reads nothing until Design has an unsaved state (#270).
            subtitle: DesignSaveStatus.subtitle(model),
            documentActions: Self.documentItems.map { action($0) },
            actions: Self.trailingItems.map { action($0) },
            inspectorWidth: Self.inspectorWidth
        ) {
            DesignSidebarTabs(model: staged(2), perform: perform)
        } content: {
            EditorDetail {
                DesignCanvas(model: staged(1), zoom: zoom, onViewport: onViewport, onZoom: onZoom, perform: perform)
            } palette: {
                if showsPanels {
                    ToolbarGroup(palette, axis: .vertical, style: .floating)
                }
            } timeline: {
                if model.showsTimeline {
                    DesignTimeline(model: model, perform: perform).transition(.move(edge: .bottom))
                }
            } status: {
                ViewerStatusBar(zoom: model.isOpen ? zoom : nil, size: model.statusSizeText) {
                    if let note {
                        Text(note)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(note)
                            .suiteControl(id: DesignControlID.statusNote, enabled: true, reason: nil)
                    }
                    if let count = model.selectionCountText {
                        Text(count)
                            .suiteControl(id: DesignControlID.statusSelection, enabled: true, reason: nil)
                    }
                    DesignSaveStatus(model: model)
                    Text(model.tool.title)
                        .help("\(DesignWorkspace.statusToolHelp): \(model.tool.title)")
                        .suiteControl(id: DesignControlID.statusTool, enabled: true, reason: nil)
                }
            }
            .animation(SuiteMotion.state(reduceMotion: reduceMotion), value: model.showsTimeline)
        } inspector: {
            if showsPanels {
                DesignInspector(model: model, perform: perform)
            } else {
                EmptyStateView("No Selection", systemImage: "square.dashed", message: "Create a file to start designing.")
            }
        }
        // A landing file's canvas, sidebar, then inspector and tool box each come a frame after the last (QB-L12, #6306).
        .task(id: model.isOpen) {
            guard model.isOpen else { landed = 0; return }
            while landed < 3 {
                try? await Task.sleep(for: .milliseconds(8))
                if Task.isCancelled { return }
                landed += 1
            }
        }
        // The close button's edited dot, from the same save state the subtitle reads (files-history FH-4).
        .suiteDocumentEdited(model.isDirty)
        // An open's "Opening <name>…" shows in this update: the command's start and its progress (P4, QB-L9).
        .onChange(of: openBegan) {
            guard let openBegan else { return }
            recorder?.mark("open-command", series: "design.open", at: openBegan)
            recorder?.mark("progress-shown", series: "design.open")
        }
        // ponytail: a Save As to a new name marks again; P4 reads the first mark only.
        .onChange(of: documentName, initial: true) {
            if documentName != nil { recorder?.mark("open-landed", series: "design.open") }
        }
        // SuiteWindow's floor leaves the floating sidebar's margin out; this one keeps it (#3080).
        .frame(minWidth: Self.windowMinimumWidth)
    }

    /// The floating tool box: one button per tool, each with its `design.tool.*` id, so it is
    /// identified and listed in `suite.controls` (ToolbarGroup registers an action's identifier).
    private var palette: [ToolbarAction] {
        DesignTool.allCases.map { tool in
            ToolbarAction(
                tool.title, systemImage: tool.systemImage, isSelected: tool == model.tool,
                unavailableHelp: tool.unavailableHelp, shortcut: tool.shortcut, identifier: DesignControlID.tool(tool)
            ) { perform(.tool(tool)) }
        }
    }

    /// One toolbar command: the Model's title, symbol, reason and identifier, sending its intent.
    private func action(_ item: DesignToolbarItem) -> ToolbarAction {
        guard let intent = item.intent else { return DesignHistoryArea.toolbarAction(model, history) }
        return ToolbarAction(
            item.title(in: model), systemImage: item.systemImage, unavailableHelp: item.unavailableHelp(in: model),
            identifier: item.identifier
        ) { perform(intent) }
    }
}
