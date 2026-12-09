// DesignCanvas.swift: the canvas of Design's editor shell: the selected page on
// SuiteUI's CanvasViewport (rulers in points, matching the status bar and the
// inspector; checkerboard; zoom), with its nodes painted by DesignArtwork, or the
// empty state with a New File button when nothing is open, behind which a
// one-point Canvas warms the process's GPU path (`renderWarmup`, #6354). Pointer drags go to
// the workspace as `.drag` with the modifier keys held, and the release as
// `.endDrag`; the workspace decides what a press hits and which tool acts. The
// pointer and the pointer handler come from DesignCanvasFeedback. The overlay
// (not clipped to the page) is, bottom to top: the layers past the page's edge,
// dimmed (DesignPastEdge), the frame names (DesignFrameLabels), the glow on what the newest agent step
// touched (DesignAgentGlow), the selection's marks (DesignSelectionMarks), the marquee
// under way (SuiteUI's SelectBoxMark), DesignTextOverlay, the inline text editor, and
// DesignCanvasFeedback's marks. `show` is the rect View > Zoom to Selection asks
// for, kept until CanvasViewport can scroll to a rect. Keys reach the
// canvas while it has focus. During an inline text edit the canvas passes no key
// handler, so CanvasViewport stops being focusable: a focusable view around the
// text field would keep the field from taking the keyboard. While the canvas has
// focus, Edit > Cut, Copy and Paste send `.cut`, `.copy` and `.paste`
// (designPasteboardCommands). While a drag or scrub is live, the page, the
// selection's marks, the marquee and the feedback are drawn from the window's
// DesignLiveDrag copy (`live.workspace ?? model`), so a sample redraws the
// canvas without running the window (D0-8a); keys and text editing read `model`.
// Those marks are DesignLiveMarks, their own views, and the page is painted from
// `live.painted`, which a marquee's samples leave alone: a marquee step on 2,000
// layers runs the marks' bodies, never this body and CanvasViewport (#5838).
// While playing, that copy shows at the live drag box's `playingFrame`, so paint,
// marks and hit-tests sample one tree. Space plays or pauses a document with keys.
// The canvas lists itself in `suite.controls` as `design.canvas.page`
// (DesignControlID.canvas) without replacing CanvasViewport's identifier.
// Content, not chrome: flat, no glass.
import DesignModel
import SuiteUI
import SwiftUI

struct DesignCanvas: View, BodyCounted {
    let model: DesignWorkspace
    var zoom = 1.0
    /// The rect Zoom to Selection asks the canvas to show (page points); stored until CanvasViewport takes it.
    var show: DesignRect?
    var onViewport: @MainActor (CGSize) -> Void = { _ in }
    var onZoom: @MainActor (Double) -> Void = { _ in }
    var perform: DesignPerform = { _ in }
    /// The window's live drag box; nil when the canvas is hosted alone.
    @Environment(\.designLiveDrag) private var live
    #if DEBUG
    @Environment(\.bodyTally) private var bodyTally
    #endif

    var body: some View {
        #if DEBUG
        let _ = bodyTally.ran(Self.self)
        #endif
        let shown = Self.shown(live?.painted ?? model, at: live?.playingFrame)
        if let page = shown.shownPage {
            canvas(page, shown: shown)
        } else {
            EmptyStateView(
                "No File Open", systemImage: "square.on.square.dashed",
                message: "Create a file to lay out frames, shapes and text.",
                action: ToolbarAction("New File", systemImage: "plus") { perform(.newFile) })
            .accessibilityIdentifier("design.new-file")
            .background(alignment: .topLeading) { Self.renderWarmup }
        }
    }

    /// One point the eye can't see, painted by a Canvas while the window is empty. A process's
    /// first Canvas layer sets up its GPU path (RenderBox's first Metal submits), which took up to
    /// 400 ms of the landing pass when it came with an opened file (#6354); here it is paid
    /// before the user picks one.
    @MainActor private static var renderWarmup: some View {
        Canvas { context, size in  // render-contract: allow a one-point warm-up behind the empty state, never over a page
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(SuiteColor.overlayInk.opacity(0.01)))
        }
        .frame(width: SuiteSize.focusRingGap, height: SuiteSize.focusRingGap)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `workspace` at the frame playback shows; itself when nothing plays.
    nonisolated fileprivate static func shown(_ workspace: DesignWorkspace, at frame: Int?) -> DesignWorkspace {
        guard let frame else { return workspace }
        var copy = workspace
        copy.setPlayhead(frame)
        return copy
    }

    /// `page` of `shown`, the painted copy while a drag or scrub lasts and `model` otherwise.
    private func canvas(_ page: DesignPage, shown: DesignWorkspace) -> some View {
        let feedback = DesignCanvasFeedback(model: shown, zoom: zoom, perform: perform)
        return CanvasViewport(
            documentSize: CGSize(width: page.frameWidth, height: page.frameHeight), zoom: zoom,
            pointer: feedback.pointer, unit: "pt", onSize: onViewport, onZoom: onZoom,
            // The Eyedropper picks through DesignSampleLoupe's tap alone, so a click picks once, not twice.
            onDrag: model.tool == .eyedropper ? nil : { perform(.drag($0, $1, .current)) }, onDragEnd: { perform(.endDrag) },
            onKey: model.editingTextID == nil ? { key($0) } : nil, onPointer: feedback.onPointer
        ) {
            DesignPageArtwork(page: page, zoom: zoom, editingTextID: model.editingTextID, lift: shown.moveLift).equatable()
        } overlay: {
            DesignPastEdge(page: page, zoom: zoom, editingTextID: model.editingTextID).equatable()
            DesignFrameLabels(labels: DesignFrameLabel.labels(on: page), zoom: zoom)
            DesignAgentGlow(step: shown.agentWork.lastStep, zoom: zoom) {
                let ids = Set(shown.newestAgentLayers)
                return page.shownNodes(ids)
            }
            .equatable()
            DesignLiveMarks(shown: shown, zoom: zoom, perform: perform)
            DesignTextOverlay(model: model, zoom: zoom, perform: perform)
            DesignLiveMarks(shown: shown, zoom: zoom, perform: perform, feedback: true)
        }
        .designPasteboardCommands(model, perform)
        // Listed under its DesignControlID; CanvasViewport keeps its own `suite.canvas` identifier.
        .suiteControl(id: DesignControlID.canvas, enabled: true, reason: nil, identifies: false)
    }

    /// The Model decides the arrows, Delete, Escape and Return (canvasKeyAction: every selected
    /// layer nudges or deletes); a tool's letter picks that tool. Anything else is left to the system.
    private func key(_ press: KeyPress) -> KeyPress.Result {
        let modifiers = DesignKeyModifiers(press.modifiers)
        guard modifiers.reachesCanvas else { return .ignored }
        if press.key == .space, modifiers.isEmpty, !model.isStill { perform(.playPause); return .handled }
        if let key = DesignCanvasKey(press.key) {
            switch model.canvasKeyAction(key, modifiers: modifiers) {
            case .nudge(let direction, let shift)?: perform(.nudge(direction, shift: shift))
            case .deleteSelection?: perform(.deleteSelection)
            case .deselect?: perform(.deselect)
            case .editText(let id)?: perform(.editText(id))
            case .enterGroup?: perform(.enterGroup)
            case .exitGroup?: perform(.exitGroup)
            case nil: return .ignored
            }
            return .handled
        }
        // The rail shows Pen disabled; its letter must not pick it either.
        guard let tool = DesignTool.picked(byTyped: press.characters) else { return .ignored }
        perform(.tool(tool))
        return .handled
    }
}

/// The marks that follow a drag sample by sample, drawn from the live copy (`shown`, the canvas's copy,
/// when nothing is live): the selection's marks and the marquee, or with `feedback` the tool feedback.
/// Views of their own, so a marquee step, which changes only these, runs their bodies and not the canvas's.
private struct DesignLiveMarks: View {
    let shown: DesignWorkspace
    let zoom: Double
    let perform: DesignPerform
    var feedback = false
    @Environment(\.designLiveDrag) private var live

    var body: some View {
        let now = live?.workspace.map { DesignCanvas.shown($0, at: live?.playingFrame) } ?? shown
        if feedback {
            DesignCanvasFeedback(model: now, zoom: zoom, perform: perform)
        } else {
            if let page = now.shownPage { DesignSelectionMarks(model: now, page: page, zoom: zoom) }
            if let marquee = now.marquee { SelectBoxMark(rect: marquee.cgRect, zoom: zoom) }
        }
    }
}

extension DesignTool {
    /// The tool `characters` pick through SuiteUI's ToolKeys: one letter, either case, of a tool the palette shows
    /// enabled; nil for any other text (AC-tools).
    static func picked(byTyped characters: String) -> DesignTool? {
        guard characters.count == 1, let key = characters.first else { return nil }
        return ToolKeys.tool(forKey: key, in: allCases)
    }
}

extension DesignCanvasKey {
    /// The canvas key `key` is, or nil for any other key.
    init?(_ key: KeyEquivalent) {
        switch key {
        case .upArrow: self = .arrow(.up)
        case .downArrow: self = .arrow(.down)
        case .leftArrow: self = .arrow(.left)
        case .rightArrow: self = .arrow(.right)
        case .delete, .deleteForward: self = .delete
        case .escape: self = .escape
        case .return: self = .enter
        default: return nil
        }
    }
}

extension DesignKeyModifiers {
    /// Every flag of `modifiers`: an arrow press carries `.numericPad`, which the Model ignores.
    init(_ modifiers: EventModifiers) {
        let pairs: [(EventModifiers, DesignKeyModifiers)] = [
            (.shift, .shift), (.command, .command), (.option, .option), (.control, .control),
            (.numericPad, .numericPad), (.capsLock, .capsLock),
        ]
        self = pairs.reduce(into: []) { held, pair in if modifiers.contains(pair.0) { held.insert(pair.1) } }
    }
}
