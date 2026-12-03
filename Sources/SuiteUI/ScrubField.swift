// ScrubField.swift: the one scrub control of an inspector, in two looks. As a
// ScrubField it is an exact number (X, Y, W, H): the value and its unit
// right-aligned on the row in semibold tabular figures, with no well of its
// own. As the bar slider (InspectorSliderRow) it is the Studio editor's
// number row, the look of Flare's easing rows: the whole 28 pt rounded row is
// the control, the label inside on the left, a lighter fill up to the value
// over five faint ticks (in the gap between the label and the value, none
// when it is too narrow), a thin marker at the value in that same gap, never
// on the text, and the value on the right (docs/design.md, Studio rows and
// chips); typing keeps the whole label and puts the field and its unit in
// the gap, outlined in the error color while its text isn't a number. Both share the rules: drag
// sideways to change the value (one step per point, Shift ten, Option a
// tenth; a modifier change re-anchors so nothing jumps), click or press
// Return to type (Return or a click away commits, Escape cancels; after
// Return or Escape the field has the keys again), arrows step with the same
// modifiers, and the bar takes Home and End, ahead of any menu item bound to
// the same bare key (ScrubKeyMonitor). A click or drag gives it the
// keys (focus interactions `.edit`), with or without keyboard navigation. Hover shows a dotted underline under the
// value; focus draws the 2 pt accent ring 1 pt outside; disabled draws at 40%.
// A ScrubTrack lets the bar move along a non-linear track (Photo's log gamma);
// its `stepped`, when set, decides the arrow, VoiceOver and Slider steps.
// Values go out through `onChange` already clamped and snapped (ScrubValue,
// NumericInput), then `onEnd` once per gesture through an EditRun (ScrubEnds):
// once per drag that changed the value, once per key press or VoiceOver step
// (even one at the range's end that changes nothing) and once per typed
// value, so a host makes each one undo step; closing the typing field without
// typing changes nothing, and a typed number commits even when it matches the
// opening text (NumericInput.committed). Under a probe host a drag reports
// series `exact-field` on the field and `bar-slider` on the bar, and a bar's
// key step `slider-key` (ScrubProbe), each with its `.work` and `.frame`
// (UpdateWork), the app-side numbers that leave XCUITest's queries out. Both looks are a real slider to
// VoiceOver and XCUI (an accessibility representation): XCUI reads the number,
// VoiceOver hears the row's text with its unit spelled out, and increment and
// decrement step as the arrows do; while typing it is the text field, and a
// mixed bar is a static text labelled with the row whose value is "Mixed".
// Owns presentation state only: the typed draft and whether it was edited,
// the drag anchor, the gesture's run, hover.
import AppKit
import SwiftUI

public struct ScrubField: View {
    /// The bar slider's extras; nil draws the plain exact-number field.
    struct Bar {
        var keyed = false
        var mixed = false
        var track: ScrubTrack?
        /// A state drawn as if it were live, for the component snapshots.
        var preview: Preview?
    }

    /// `invalid` is the typing field holding text that isn't a number.
    enum Preview { case hover, focus, dragging, editing, invalid }

    private let label: String
    private let value: Double
    private let range: ClosedRange<Double>
    private let step: Double
    private let unit: String
    private let decimals: Int
    private let onChange: @MainActor (Double) -> Void
    private let onEnd: @MainActor () -> Void
    private let bar: Bar?
    @State private var draft: String?
    @State private var edited = false
    @State private var anchor: (position: Double, x: CGFloat, multiplier: Double)?
    @State private var hovering = false
    @State private var ends = ScrubEnds()
    @Environment(\.scrubProbe) private var probe
    @FocusState private var isTyping: Bool
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @State private var keys = ScrubKeyMonitor()

    /// `label` names the field for VoiceOver and the typing field; it is not
    /// drawn (InspectorRow draws the label). `step` defaults to
    /// ScrubValue.defaultStep(for: range). `decimals` is how many places it
    /// shows; typing may still give more.
    public init(
        _ label: String, value: Double, in range: ClosedRange<Double>, step: Double? = nil, unit: String = "",
        decimals: Int = 2, onChange: @escaping @MainActor (Double) -> Void, onEnd: @escaping @MainActor () -> Void = {}
    ) {
        self.init(
            label, value: value, in: range, step: step, unit: unit, decimals: decimals, bar: nil, onChange: onChange,
            onEnd: onEnd)
    }

    init(
        _ label: String, value: Double, in range: ClosedRange<Double>, step: Double?, unit: String, decimals: Int,
        bar: Bar?, onChange: @escaping @MainActor (Double) -> Void, onEnd: @escaping @MainActor () -> Void = {}
    ) {
        self.label = label
        self.value = value
        self.range = range
        self.step = step ?? ScrubValue.defaultStep(for: range)
        self.unit = unit
        self.decimals = decimals
        self.onChange = onChange
        self.onEnd = onEnd
        self.bar = bar
        switch bar?.preview {
        case .hover: _hovering = State(initialValue: true)
        case .dragging: _anchor = State(initialValue: (value, 0, 1))
        case .editing: _draft = State(initialValue: NumericInput.format(value))
        case .invalid: _draft = State(initialValue: "abc")
        default: break
        }
    }

    private var track: ScrubTrack {
        bar?.track ?? ScrubTrack(positions: range, step: step, position: { $0 }, value: { $0 })
    }

    public var body: some View {
        let editing = draft != nil
        let ring = isFocused || editing || bar?.preview == .focus
        let invalid = draft.map { !NumericInput.accepts($0) } ?? false
        let radius = bar == nil ? SuiteRadius.field : SuiteRadius.row
        // The keys go to the field before the menu bar while it holds them (ScrubKeyMonitor).
        let holdsKeys = isFocused && !editing && isEnabled && activeState == .key
        let _ = handKeys(holdsKeys)
        Group {
            if let bar { barBody(bar) } else { valueText(SuiteColor.textPrimary) }
        }
        .lineLimit(1)
        .contentShape(.rect)
        .overlay {
            if ring {
                let out = SuiteSize.focusRingGap + SuiteSize.focusRing / 2
                RoundedRectangle(cornerRadius: radius + out)
                    .stroke(invalid ? SuiteColor.stateError : SuiteColor.accent, lineWidth: SuiteSize.focusRing)
                    .padding(-out)
            }
        }
        .opacity(isEnabled ? 1 : SuiteColor.disabledOpacity)
        .pointerStyle(editing || !isEnabled ? nil : .columnResize)
        .gesture(scrub, isEnabled: !editing && isEnabled)
        // .edit, not .activate: an activate-only view is button-like and
        // takes focus only with keyboard navigation on system-wide, so the
        // arrows and Home/End never reached the bar on a default Mac.
        .focusable(!editing && isEnabled, interactions: .edit)
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .home, .end, .return, .space]) { press($0) }
        .onChange(of: holdsKeys, initial: true) { _, holds in keys.watch(holds) }
        .onDisappear { keys.watch(false) }
        .animation(SuiteMotion.state(reduceMotion: reduceMotion), value: hovering)
        .animation(SuiteMotion.state(reduceMotion: reduceMotion), value: anchor == nil)
        .help(label)
        .modifier(ScrubAccessibility(
            label: label, spoken: NumericInput.spoken(value, decimals: decimals, unit: unit), editing: editing,
            mixed: bar?.mixed ?? false, track: track, position: track.position(value), adjust: adjust))
    }

    /// The bar slider, drawn as the Studio editor's number row (Flare's easing
    /// rows): a 28 pt filled rounded row, five faint ticks in the gap between
    /// the label and the value, a thin `marker` at the value inside that gap
    /// (never on the text, #2963) and a lighter fill up to it. While typing, the
    /// label keeps its full width and the field with its unit takes the gap,
    /// with no marker, ticks or fill under it (#2952).
    private func barBody(_ bar: Bar) -> some View {
        let dragging = anchor != nil
        let keyed = bar.keyed && !dragging
        let editing = draft != nil
        let fraction = ScrubValue.fraction(track.position(value), in: track.positions)
        let mixed = bar.mixed
        let mark = dragging ? SuiteColor.markerDragging : keyed ? SuiteColor.stateKeyed : SuiteColor.marker
        return HStack(spacing: SuiteSpacing.s) {
            Text(label).font(SuiteFont.inspectorLabel).foregroundStyle(SuiteColor.secondaryText)
                // The priority goes outside fixedSize, or the HStack never sees it and splits the room
                // between the label and the ticks' lane, truncating the label (#3262).
                .fixedSize(horizontal: editing, vertical: false).layoutPriority(1)
            if editing {
                Spacer(minLength: 0)
                valueText(SuiteColor.textPrimary)
            } else {
                // The ticks and the marker fill the gap between the label and the value, never the text.
                Canvas { context, size in
                    let d = SuiteSize.studioTick
                    for x in Self.tickXs(gap: size.width) {
                        let dot = CGRect(x: x - d / 2, y: (size.height - d) / 2, width: d, height: d)
                        context.fill(Path(ellipseIn: dot), with: .color(Color.primary.opacity(0.22)))
                    }
                    guard !mixed else { return }
                    let height = SuiteSize.studioRow - 2 * SuiteSpacing.markerInset
                    let x = Self.markerX(fraction: fraction, gap: size.width)
                    context.fill(Path(CGRect(x: x - d / 2, y: (size.height - height) / 2, width: d, height: height)), with: .color(mark))
                }
                .frame(minWidth: SuiteSpacing.s, maxWidth: .infinity)
                .anchorPreference(key: BarLaneKey.self, value: .bounds) { $0 }
                .accessibilityHidden(true)
                valueText(keyed ? SuiteColor.stateKeyed : Color.primary, mixed: bar.mixed).fixedSize()
            }
        }
        .padding(.horizontal, SuiteSpacing.m)
        .frame(maxWidth: .infinity)
        .backgroundPreferenceValue(BarLaneKey.self) { lane in
            // The fill ends at the marker: the gap's start plus the marker's place in it.
            GeometryReader { geo in
                if let lane, !bar.mixed {
                    let gap = geo[lane]
                    Rectangle().fill(dragging ? SuiteColor.studioFillActive : SuiteColor.studioFill)
                        .frame(width: max(gap.minX + Self.markerX(fraction: fraction, gap: gap.width), 0))
                }
            }
        }
        .frame(height: SuiteSize.studioRow)
        .background(hovering && !dragging && isEnabled ? SuiteColor.field : SuiteColor.panelRaised)
        .clipShape(RoundedRectangle(cornerRadius: SuiteRadius.row))
    }

    /// Where the bar's marker sits across the `gap` points between its label
    /// and its value, for a value `fraction` of the way along the track: a
    /// whole 2 pt marker inside the gap from its start (0) to its end (1),
    /// the ticks' lane; the gap's middle when it is narrower than the marker.
    nonisolated static func markerX(fraction: Double, gap: CGFloat) -> CGFloat {
        let d = SuiteSize.studioTick
        guard gap > d else { return max(gap, 0) / 2 }
        let along = fraction.isNaN ? 0 : min(max(fraction, 0), 1)
        return d / 2 + (gap - d) * CGFloat(along)
    }

    /// Where the bar's five ticks sit across the `gap` points the row leaves
    /// between its label and its value (already `SuiteSpacing.s` clear of
    /// each): spread evenly, whole dots inside it; none when the gap can't
    /// space them `SuiteSpacing.xs` apart (a long label and a wide value on a
    /// narrow row).
    nonisolated static func tickXs(gap: CGFloat) -> [CGFloat] {
        let d = SuiteSize.studioTick
        let lane = gap - d
        guard lane >= 4 * SuiteSpacing.xs else { return [] }
        return (0..<5).map { d / 2 + lane * CGFloat($0) / 4 }
    }

    /// The value with its unit, or the typing field and its unit on one inset
    /// well: the exact field's 56 pt, the bar's gap up to that (#2952). Text
    /// that isn't a number reads in the error color, with help naming the range.
    @ViewBuilder
    private func valueText(_ color: Color, mixed: Bool = false) -> some View {
        if let text = draft {
            let valid = NumericInput.accepts(text)
            HStack(spacing: 0) {
                TextField(label, text: Binding(get: { draft ?? "" }, set: {
                    draft = $0
                    edited = true
                }))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .focused($isTyping)
                    // One field types at a time, so one id finds it (the audit's identifier check).
                    .accessibilityIdentifier("suite.scrub.typing")
                    .task { await takeFocus() }
                    .onSubmit { commit(refocus: true) }
                    .onExitCommand {
                        draft = nil
                        Task { await takeBackKeys() }
                    }
                    .onChange(of: isTyping) { _, typing in if !typing { commit() } }
                if !unit.isEmpty {
                    Text(unit.first?.isLetter == true ? " " + unit : unit).fixedSize()
                        .accessibilityHidden(true)
                }
            }
            .font(SuiteFont.inspectorValue)
            .foregroundStyle(valid ? SuiteColor.textPrimary : SuiteColor.stateError)
            .padding(.horizontal, SuiteSpacing.xs)
            .frame(minWidth: bar == nil ? SuiteSize.inspectorField : nil, maxWidth: SuiteSize.inspectorField)
            .background(SuiteColor.fieldActive, in: .rect(cornerRadius: SuiteRadius.field))
            .help(valid ? label : NumericInput.rangeHelp(range, decimals: decimals, unit: unit))
        } else {
            Text(mixed ? "Mixed" : NumericInput.text(value, decimals: decimals, unit: unit))
                .font(SuiteFont.inspectorValue)
                .foregroundStyle(color)
                .underline(hovering && isEnabled, pattern: .dot)
                .frame(minWidth: bar == nil ? SuiteSize.inspectorField : nil, alignment: .trailing)
                .background {
                    // The well while scrubbing reaches past the text, so the value never moves.
                    if bar == nil && anchor != nil {
                        RoundedRectangle(cornerRadius: SuiteRadius.field).fill(SuiteColor.fieldActive).padding(-SuiteSpacing.xs)
                    }
                }
        }
    }

    /// A press that moves 2 points sideways starts a scrub counted from those
    /// 2 points (ScrubValue.dragOrigin); one that doesn't is a click and opens
    /// the typing field.
    private var scrub: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let start = ProcessInfo.processInfo.systemUptime
                let flags = NSEvent.modifierFlags
                let multiplier = ScrubValue.multiplier(shift: flags.contains(.shift), option: flags.contains(.option))
                if anchor?.multiplier != multiplier {
                    let width = Double(drag.translation.width)
                    guard let origin = ScrubValue.dragOrigin(width, restarting: anchor != nil) else { return }
                    anchor = (track.position(value), CGFloat(origin), multiplier)
                }
                guard let anchor else { return }
                let eventTime = NSApp.currentEvent?.timestamp ?? ProcessInfo.processInfo.systemUptime
                let changed = set(position: ScrubValue.dragged(
                    from: anchor.position, by: Double(drag.translation.width - anchor.x), step: track.step,
                    multiplier: multiplier, in: track.positions))
                if changed { report(eventTime, start: start, series: ScrubProbe.dragSeries(isBar: bar != nil)) }
            }
            .onEnded { _ in
                if anchor == nil { beginTyping() } else if ends.released() { onEnd() }
                anchor = nil
            }
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        let (shift, option) = (press.modifiers.contains(.shift), press.modifiers.contains(.option))
        switch press.key {
        case .upArrow, .rightArrow: return take(.step(.increment, shift: shift, option: option)) ? .handled : .ignored
        case .downArrow, .leftArrow: return take(.step(.decrement, shift: shift, option: option)) ? .handled : .ignored
        case .home: return take(.step(.home, shift: shift, option: option)) ? .handled : .ignored
        case .end: return take(.step(.end, shift: shift, option: option)) ? .handled : .ignored
        case .return, .space: return take(.type) ? .handled : .ignored
        default: return .ignored
        }
    }

    /// Gives the monitor this body's `take` while the field holds the keys, and nothing otherwise: the handler
    /// holds this field, and with it the monitor in its state.
    private func handKeys(_ holds: Bool) {
        if holds { keys.handle = { take($0) } } else { keys.handle = nil }
    }

    /// A key on the field, from its own key press or ScrubKeyMonitor: an arrow steps it, Home and End take a bar
    /// to its ends, Return and Space open the typing field. False for a key it doesn't take now.
    private func take(_ press: ScrubKeyMonitor.Press) -> Bool {
        guard draft == nil, isEnabled else { return false }
        let start = ProcessInfo.processInfo.systemUptime
        guard case .step(let key, let shift, let option) = press else {
            beginTyping()
            return true
        }
        guard bar != nil || (key != .home && key != .end) else { return false }
        let eventTime = NSApp.currentEvent?.timestamp ?? ProcessInfo.processInfo.systemUptime
        let changed = set(position: ScrubValue.pressed(
            key, from: track.position(value), shift: shift, option: option, on: track))
        if changed && bar != nil { report(eventTime, start: start, series: ScrubProbe.keySeries) }
        if ends.stepped() { onEnd() }
        return true
    }

    /// VoiceOver's increment and decrement, and XCUI's adjust, on the bar.
    private func adjust(_ position: Double) {
        set(position: position)
        if ends.stepped() { onEnd() }
    }

    /// Sends the clamped value at `position` when it differs from the shown
    /// one; a drag's first change opens its run. True when it changed.
    @discardableResult
    private func set(position: Double) -> Bool {
        let next = NumericInput.clamp(track.value(position), to: range)
        guard next != value else { return false }
        if anchor != nil, !ends.isOpen { _ = ends.changed() }
        onChange(next)
        return true
    }

    /// A drag or key sample on `series`, shown by the next main-actor turn
    /// after the change (the host's update has run by then), and the step's
    /// own `.work` and `.frame` from its handler's `start` (UpdateWork).
    private func report(_ eventTime: Double, start: Double, series: String) {
        guard let probe else { return }
        UpdateWork.record(series, start: start, into: probe.record)
        Task { @MainActor in
            probe.record(ScrubProbe.sample(series, eventTime: eventTime, shownAt: ProcessInfo.processInfo.systemUptime))
        }
    }

    /// Asks for the keyboard until the typing field has it; a request made as it
    /// appears is refused while the canvas holds the keys (as DesignTextEditor).
    /// ponytail: polls up to a third of a second, until SwiftUI can wait for focus.
    private func takeFocus() async {
        for _ in 0..<10 where !isTyping && !Task.isCancelled {
            isTyping = true
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// Gives the keys back to the field once its typing field has gone, so the
    /// arrows step it. The field isn't focusable while it types, so a request
    /// made in the update that closes the typing field may land before it is
    /// focusable again; it waits a turn, then asks until it holds.
    /// ponytail: polls up to a third of a second, as takeFocus does.
    private func takeBackKeys() async {
        for _ in 0..<10 where !isFocused && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(30))
            isFocused = true
        }
    }

    /// Swaps in the typing field; it takes focus as it appears.
    private func beginTyping() {
        guard isEnabled else { return }
        draft = NumericInput.format(value)
        edited = false
    }

    private func commit(refocus: Bool = false) {
        guard let text = draft else { return }
        draft = nil
        if refocus { Task { await takeBackKeys() } }
        guard edited else { return }
        let parsed = NumericInput.committed(text, in: range, keeping: value, edited: edited)
        if parsed != value { onChange(parsed) }
        if ends.stepped() { onEnd() }
    }
}

/// One gesture, one end, for ScrubField, over the suite's EditRun: a drag's
/// changes open one run and its release closes it, so a drag that changed
/// nothing ends nothing; a key press, a VoiceOver step and a typed value are
/// each a change and an end in one call, so a press at the range's end that
/// changes nothing still ends once. ScrubFieldEndTests drive it.
struct ScrubEnds: Equatable, Sendable {
    private(set) var run = EditRun()

    var isOpen: Bool { run.isOpen }
    var ends: Int { run.ends }

    /// A drag sample that changed the value; true when it opened the run.
    mutating func changed() -> Bool { run.change() }

    /// The drag's release: true exactly once per drag that changed the value.
    mutating func released() -> Bool { run.end() }

    /// A key press, VoiceOver step or typed value: true, once.
    mutating func stepped() -> Bool {
        _ = run.change()
        return run.end()
    }
}

/// The bar's gap between its label and its value, where its ticks and marker
/// sit, so its fill can end at the marker in the same layout pass.
private struct BarLaneKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Where a ScrubField reports its samples: the exact field's drag on series
/// `exact-field` and the bar's on `bar-slider` (SP1), and a bar's arrow-key
/// step on `slider-key` (SP6); a probe host sets it, and nil records nothing.
struct ScrubProbe: Sendable {
    static let fieldSeries = "exact-field"
    static let barSeries = "bar-slider"
    static let keySeries = "slider-key"
    let record: @MainActor @Sendable (ProbeSample) -> Void

    /// The series a drag reports on: the bar's or the exact field's.
    static func dragSeries(isBar: Bool) -> String { isBar ? barSeries : fieldSeries }

    static func sample(_ series: String = fieldSeries, eventTime: Double, shownAt: Double) -> ProbeSample {
        ProbeSample(series: series, eventTime: eventTime, shownAt: shownAt)
    }
}

extension EnvironmentValues {
    /// Where a ScrubField reports its probe samples; nil records nothing.
    var scrubProbe: ScrubProbe? {
        get { self[ScrubProbeKey.self] }
        set { self[ScrubProbeKey.self] = newValue }
    }
}

private struct ScrubProbeKey: EnvironmentKey {
    static let defaultValue: ScrubProbe? = nil
}

/// Both looks are a real slider over the track (so XCUI finds `sliders[label]`
/// and reads the number as AXValue; a plain element sent its value only as the
/// description, so XCUI read "" and VoiceOver heard no value, #4822), spoken
/// with the unit, except while typing, when the text field shows through, as
/// a text field, and while mixed, when the slider's number would be a
/// meaningless 0, as an adjustable static text reading "Mixed". The slider takes no `step:`: a stepped Slider
/// builds one tick per step on every body pass (200,001 for Halo's X), so it
/// snaps a set value itself and steps through its adjustable action.
struct ScrubAccessibility: ViewModifier {
    let label: String
    let spoken: String
    let editing: Bool
    let mixed: Bool
    let track: ScrubTrack
    let position: Double
    let adjust: @MainActor (Double) -> Void

    func body(content: Content) -> some View {
        if mixed, !editing {
            content.accessibilityRepresentation {
                // A Slider's AXValue is its number (0 here) whatever its value text says, and a static text's
                // label becomes its AXValue unless a value is set: label and value both, so XCUI reads "Mixed".
                Text(verbatim: "Mixed")
                    .accessibilityLabel(label)
                    .accessibilityValue(Text(verbatim: "Mixed"))
                    .accessibilityAdjustableAction(step)
            }
        } else if !editing {
            content.accessibilityRepresentation {
                Slider(
                    value: Binding(get: { position }, set: { adjust(ScrubValue.snapped($0, to: track.step, in: track.positions)) }),
                    in: track.positions
                ) {
                    Text(label)
                }
                .accessibilityValue(spoken)
                .accessibilityAdjustableAction(step)
            }
        } else {
            content.accessibilityElement(children: .contain).accessibilityLabel(label)
        }
    }

    /// VoiceOver's increment and decrement, on the field and on the Slider
    /// representation: one step along the track, the track's own when it
    /// has one (ScrubTrack.stepped), as an arrow key steps.
    private func step(_ direction: AccessibilityAdjustmentDirection) {
        guard let next = Self.stepped(direction, from: position, on: track) else { return }
        adjust(next)
    }

    /// The track position after one VoiceOver step from `position`: exactly
    /// what the unmodified arrow key gives (ScrubValue.pressed on the track);
    /// nil for a direction that isn't increment or decrement.
    static func stepped(
        _ direction: AccessibilityAdjustmentDirection, from position: Double, on track: ScrubTrack
    ) -> Double? {
        switch direction {
        case .increment: ScrubValue.pressed(.increment, from: position, on: track)
        case .decrement: ScrubValue.pressed(.decrement, from: position, on: track)
        default: nil
        }
    }
}
