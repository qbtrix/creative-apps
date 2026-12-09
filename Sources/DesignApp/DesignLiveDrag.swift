// DesignLiveDrag.swift: the live drag box (design-window D0-8a). Every write
// to the window's DesignWorkspace re-runs DesignWindow and lays out the whole
// editor (toolbar, palette, sidebar, inspector, menus), so a canvas drag that
// wrote the workspace per pointer sample ran the window per sample. Instead the
// press goes to the workspace (the selection shows at once), or to the copy
// alone when it shows nothing (a quiet press, #6281), and the later
// samples go here, to a copy of it (DesignLiveEdit) that only the canvas
// reads: DesignLiveMarks draws `live.workspace ?? model`, DesignCanvas paints
// `painted`, the same copy except that a marquee's samples leave it (they
// select, never move the page), so a marquee step skips the canvas body. The inspector reads `scrubbed`, the copy
// only a scrub's values set (a style row's, the Rotation bar's or a fill editor
// drag), so a canvas drag never reruns the Opacity, Corners, Stroke and Fill
// rows per sample (each walks every layer for its lock help, 2,000 on `crowd`).
// `begin` and `clear` write `scrubbed` only when it is set, so a canvas drag's
// press and release don't wake those rows either. Mouse-up (`land(into:)`)
// replays the last sample into the workspace through its own methods, then
// `endDrag`, so the window changes once and records one step; the window
// writes that workspace and `clearAfterLanding()` drops the copy a turn later,
// so the canvas never draws the old workspace in between. `preview` and `land`
// do the same for an inspector scrub. DesignWindow owns one and hands it down
// as the `designLiveDrag` environment value; without one (a view hosted alone)
// the canvas draws the workspace. `playingFrame` is the frame playback or a
// timeline scrub shows (DesignPlayer+Kernel.swift), read by the canvas alone;
// `landingFrame` is the one the timeline follows until it lands, so a tick
// never runs the window or the lanes. Presentation state only.
import DesignModel
import Observation
import SuiteKernel
import SwiftUI

@MainActor @Observable final class DesignLiveDrag {
    private var edit = DesignLiveEdit()
    /// Set from `clearAfterLanding()` until its clear runs: the copy still shows, but nothing is live.
    @ObservationIgnored private var isLanding = false

    /// The frame playback or a timeline scrub shows; nil when neither is under way.
    var playingFrame: Int?
    /// A frame shown ahead of its landing as the playhead: a scrub's, or play once's last frame. The timeline
    /// follows it (DesignTimeline.swift); a play tick never sets it, so a tick rebuilds no lanes.
    var landingFrame: Int?
    /// The player is running (the transport's Play reads Pause).
    var isPlaying = false
    /// Play wraps at the end instead of stopping (the transport's Loop).
    var playLoops = false

    /// The copy the canvas draws while a drag or scrub lasts; nil with none live.
    var workspace: DesignWorkspace? { edit.workspace }
    /// The copy DesignCanvas paints the page from: `workspace`, except that a marquee's samples, which
    /// select and leave the page as it was, don't move it. So a marquee step runs only the live marks
    /// (DesignLiveMarks), never the canvas body and its viewport (#5838).
    private(set) var painted: DesignWorkspace?
    /// The copy the inspector shows: a scrub's alone. A canvas sample never sets it, so a drag doesn't run
    /// and lay out the inspector per pointer sample (the rows show the workspace until mouse-up).
    private(set) var scrubbed: DesignWorkspace?
    /// A drag or scrub is under way: the next sample or value goes to the copy, not a new `begin`.
    var isLive: Bool { workspace != nil && !isLanding }

    /// Starts showing a copy of `model`, after the press went to it.
    func begin(from model: DesignWorkspace) {
        isLanding = false
        edit.begin(from: model)
        painted = edit.workspace
        if scrubbed != nil { scrubbed = nil }
    }

    /// Starts showing `pressed`, a quiet press's copy; landing makes the press on the workspace first.
    func begin(from pressed: DesignWorkspace, replaying start: DesignPoint, modifiers: DesignModifiers) {
        isLanding = false
        edit.begin(from: pressed, replaying: start, modifiers: modifiers)
        painted = edit.workspace
        if scrubbed != nil { scrubbed = nil }
    }

    /// One pointer sample, run on the copy only.
    func sample(from start: DesignPoint, to end: DesignPoint, modifiers: DesignModifiers) {
        edit.sample(from: start, to: end, modifiers: modifiers)
        if edit.workspace?.marquee == nil { painted = edit.workspace }
    }

    /// One value of an inspector scrub, shown on the copy only.
    func preview(_ change: DesignStyleChange) {
        edit.preview(change)
        scrubbed = edit.workspace
        painted = scrubbed
    }

    /// One fill editor intent of a drag, run on the copy only.
    func preview(_ intent: GradientIntent) {
        edit.preview(intent)
        scrubbed = edit.workspace
        painted = scrubbed
    }

    /// One value of a transform scrub, shown on the copy only.
    func preview(_ intent: TransformIntent) {
        edit.preview(intent)
        scrubbed = edit.workspace
        painted = scrubbed
    }

    /// Replays the last sample or value into `model` as one step; a refused value's reason. The
    /// copy stays shown until `clear()` or `clearAfterLanding()`.
    @discardableResult
    func land(into model: inout DesignWorkspace) -> DesignRefusal? {
        var done = edit
        return done.end(into: &model)
    }

    /// Stops showing the copy.
    func clear() {
        isLanding = false
        edit = DesignLiveEdit()
        painted = nil
        // Only a scrub set it, so a canvas drag's clear doesn't wake the rows that read it.
        if scrubbed != nil { scrubbed = nil }
    }

    /// Stops showing the copy on the next main-actor turn, once the window has passed the canvas
    /// the workspace `land(into:)` wrote. Clearing at once let the canvas, which watches this box
    /// and not the window, draw the old workspace for a frame: the dragged layer back at its start
    /// and the guides gone. A `begin` before then keeps its copy.
    func clearAfterLanding() {
        isLanding = true
        Task { @MainActor [weak self] in if self?.isLanding == true { self?.clear() } }
    }

    /// `land(into:)`, then `clear()`; a refused value's reason.
    @discardableResult
    func end(into model: inout DesignWorkspace) -> DesignRefusal? {
        defer { clear() }
        return land(into: &model)
    }
}

extension EnvironmentValues {
    /// The window's live drag box; nil outside a DesignWindow.
    @Entry var designLiveDrag: DesignLiveDrag?
}
