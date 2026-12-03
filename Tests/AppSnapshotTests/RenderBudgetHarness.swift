// RenderBudgetHarness.swift: the real-window render budget harness, the feel
// gate's shared host (Tests/render-budgets.md has the budgets and targets).
// RenderBudgetWindow hosts an app's real window view on a fixture in a
// CountingHostingView inside a 1280 x 820 borderless window ordered in far
// off every screen: never shown, but it gets AppKit's display cycle and mouse
// events. Accessibility is turned on first, so elements are found by
// identifier and every run builds the same tree (the cost an accessibility
// client adds is part of what it measures). The search walks each element's
// accessibility children and then a view's subviews, since a List's rows
// hide what they hold from a test process's accessibility walk.
//
// It drives scripted steps, each paced at 120 Hz and timed on its own clock as
// the event's work plus the layout and display it forced: a mouse drag of N
// samples, clicks, a split-divider drag, a scroll, N increments of an
// adjustable element, a segmented-control segment pick and N ticks of any
// closure (a fake refresh link). A segment is picked by setting it and
// sending the control's action, never by an accessibility press, which
// ends the test process in a later test (#5883).
// `measure` turns one interaction into a RenderStep: the window body's runs
// (a debug-only `bodyRuns` counter the caller reads; each window puts its own
// BodyTally in its environment and reports to the running test's, so the
// counter reads this test's windows, never a parallel suite's), the root hosting view's
// layout passes, their time and (`longestLayout`) the longest one, the per-step p50 / p95 (FrameProbe's nearest
// rank), the slowest step and the opening (the slower of the press and the
// first sample), the `stall` (how late a 120 Hz tick woke) and the `busy`
// (the longest run-loop pass, wake to idle, Core Animation's commit included).
// A tick's lateness has a floor of about 30 ms in the test process even with
// no window open, so a main-thread stall budget (QB-L12) gates `busy`. `expectBodies` gates a body count; `expectP95` judges time and
// belongs only in tests Tests/perf-suites.txt lists.
//
// What a test process can't drive: it is never the active app, so every press
// is a window-activation click, which a SwiftUI gesture ignores unless it opts
// in (`allowsWindowActivationEvents`); SwiftUI's own canvases and AppKit
// controls take them, inspector scrub rows and Halo's viewer don't yet. Keys
// need a key window, which it can't have either. A `keyCapable` window refuses
// key while each scripted mouse event goes through, or AppKit would eat every
// press as the click that makes it key, which it never becomes (so a click
// could never focus a panel in another hosting view, such as an inspector's).
// Nor can it run a system
// drag: a real session waits for a window-server mouse-up forever (#2971), so
// once a harness window opens, DragSessions hands every `.draggable` drag an
// idle session that never starts. macOS only.
import AppKit
import SwiftUI
import Testing

@testable import SuiteUI

/// What one scripted interaction cost the window.
struct RenderStep: CustomStringConvertible {
    let name: String
    /// Events or ticks sent.
    let steps: Int
    /// The window body's runs during the interaction; nil in release, which has no counter.
    let bodies: Int?
    /// NSHostingView layout passes and the milliseconds spent in them.
    let layouts: Int
    let layoutMilliseconds: Double
    /// Per-step main-thread milliseconds: sendEvent plus the layout and display it forced.
    let p50: Double
    let p95: Double
    /// The slowest single step, the press included; a one-off hitch the p95 hides.
    let slowest: Double
    /// The slower of the first two steps, the press and the first sample (#6281).
    let opening: Double
    /// The longest the main thread was busy between ticks: how late a tick woke past its 1/120 s slot or the
    /// end of the step before it. Work SwiftUI runs from the run loop's observers, such as a List landing its
    /// rows, blocks there, outside every timed step (#6306).
    var stall: Double = 0
    /// The longest the main thread stayed busy in one run-loop pass, from waking to going idle again, its
    /// observers (layout, Core Animation's commit) included: a main-thread stall as QB-L12 counts it.
    var busy: Double = 0

    var description: String {
        "RENDER-BUDGET \(name): steps \(steps) | window bodies \(bodies.map(String.init) ?? "n/a") | layout passes "
            + "\(layouts) (\(String(format: "%.1f", layoutMilliseconds)) ms) | step p50 \(String(format: "%.2f", p50)) ms "
            + "p95 \(String(format: "%.2f", p95)) ms slowest \(String(format: "%.2f", slowest)) ms "
            + "opening \(String(format: "%.2f", opening)) ms stall \(String(format: "%.2f", stall)) ms "
            + "busy \(String(format: "%.2f", busy)) ms"
    }
}

/// Times the main run loop's passes while it lives: from each wake (`afterWaiting`, before any other
/// observer) to the next idle (`beforeWaiting`, after every other observer, Core Animation's commit included).
/// Main thread only.
private final class BusyMeter {
    private(set) var longest = 0.0
    private var woke = CFAbsoluteTimeGetCurrent()
    private var observers: [CFRunLoopObserver] = []

    init() {
        let wake = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) {
            [weak self] _, _ in self?.woke = CFAbsoluteTimeGetCurrent()
        }
        let idle = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) {
            [weak self] _, _ in
            guard let self else { return }
            self.longest = max(self.longest, (CFAbsoluteTimeGetCurrent() - self.woke) * 1000)
        }
        observers = [wake, idle].compactMap { $0 }
        observers.forEach { CFRunLoopAddObserver(CFRunLoopGetMain(), $0, .commonModes) }
    }

    func stop() { observers.forEach { CFRunLoopObserverInvalidate($0) } }
}

/// The harness's borderless window, allowed to be key so a test's key presses reach it. It refuses key while a
/// scripted mouse event goes through, so AppKit delivers that event as it does to a plain window instead of
/// eating it as an activation click for a window the inactive test process never makes key.
private final class KeyCapableWindow: NSWindow {
    var sendingMouse = false
    override var canBecomeKey: Bool { !sendingMouse }
}

/// An app's real window hosted off screen, driven by scripted events.
@MainActor final class RenderBudgetWindow<Content: View> {
    let host: CountingHostingView<BodyTallied<Content>>
    let window: NSWindow
    /// This window's own body runs (SuiteUI's BodyTally, in its environment). Unless it was opened with
    /// `underTest: false` they count in the test's `bodyRuns` too.
    let tally: BodyTally
    /// The view the window hosts; set it to show another.
    var rootView: Content {
        get { host.rootView.content }
        set { host.rootView.content = newValue }
    }
    /// Wall milliseconds of each step in the interaction being measured.
    private var stepTimes: [Double] = []
    /// Milliseconds the main thread kept each tick of the interaction from waking on time (RenderStep.stall).
    private var stalls: [Double] = []

    /// `keyCapable` builds a window that may become key, for a test that sends keys. Never isa-swizzle the window
    /// instead: it is KVO-observed from the start, and a swapped class makes its dealloc throw (NSRangeException
    /// on "_windowLayerContext") in whichever test is running when it is freed. `underTest: false` opens a
    /// neighbour whose bodies never count in the test's `bodyRuns`.
    init(
        _ view: Content, size: CGSize = CGSize(width: 1280, height: 820), keyCapable: Bool = false,
        underTest: Bool = true
    ) {
        _ = DragSessions.faked
        _ = TestDefaults.registered
        // The accessibility tree, which `element` and `label` read, is built only for a client that asks;
        // turned on before the window exists so every run builds it the same way.
        for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
            NSApplication.shared.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: attribute))
        }
        tally = BodyTally.forNewWindow(underTest: underTest)
        host = CountingHostingView(rootView: BodyTallied(content: view, tally: tally))
        let frame = CGRect(origin: .zero, size: size)
        host.frame = frame
        let kind = keyCapable ? KeyCapableWindow.self : NSWindow.self
        window = kind.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // No close animation: with the display asleep (an unattended run) it never ends, and it holds the window,
        // its hosting view and the document in its state for the life of the process.
        window.animationBehavior = .none
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
    }

    func close() { window.close() }

    /// Lets SwiftUI settle: `milliseconds` of run-loop turns.
    func settle(_ milliseconds: Int = 300) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    /// Runs `interaction` and reports what it cost; `bodies` reads the window's body counter.
    func measure(
        _ name: String, bodies: () -> Int?, _ interaction: () async throws -> Void
    ) async throws -> RenderStep {
        let before = bodies()
        let layouts = host.layouts
        let layoutTime = host.layoutTime
        stepTimes = []
        stalls = []
        let busy = BusyMeter()
        try await interaction()
        try await settle(100)
        busy.stop()
        let times = stepTimes.sorted()
        let step = RenderStep(
            name: name, steps: times.count, bodies: bodies().map { $0 - (before ?? 0) },
            layouts: host.layouts - layouts, layoutMilliseconds: host.layoutTime - layoutTime,
            p50: SuiteFrameProbe.nearestRank(times, 0.5) ?? 0, p95: SuiteFrameProbe.nearestRank(times, 0.95) ?? 0,
            slowest: times.last ?? 0, opening: stepTimes.prefix(2).max() ?? 0, stall: stalls.max() ?? 0,
            busy: busy.longest)
        print(step)
        return step
    }

    // MARK: Steps

    /// One timed step: `action`, then the layout and display it forced.
    func timed(_ action: () -> Void) {
        let clock = ContinuousClock()
        let began = clock.now
        action()
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        stepTimes.append(Double((clock.now - began) / .microseconds(1)) / 1000)
    }

    /// `count` calls of `tick(i)`, one per real 1/120 s, each a timed step.
    func ticks(_ count: Int, _ tick: (Int) -> Void) async throws {
        let clock = ContinuousClock()
        let began = clock.now
        var ready = began
        for i in 1...count {
            let due = Swift.max(began + .microseconds(8_333 * i), ready)
            try await Task.sleep(until: due, clock: clock)
            stalls.append(Double((clock.now - due) / .microseconds(1)) / 1000)
            timed { tick(i) }
            ready = clock.now
        }
    }

    /// A mouse-down at `start`, `samples` dragged events at 120 Hz along `path(i)` (window points), and a mouse-up
    /// unless `release` is false.
    func drag(from start: CGPoint, samples: Int = 120, release: Bool = true, path: (Int) -> CGPoint) async throws {
        timed { send(.leftMouseDown, at: start) }
        try await ticks(samples) { send(.leftMouseDragged, at: path($0)) }
        if release { timed { send(.leftMouseUp, at: path(samples)) } }
    }

    /// A straight drag from `start` by `offset` over `samples` events.
    func drag(from start: CGPoint, by offset: CGVector, samples: Int = 120) async throws {
        try await drag(from: start, samples: samples) {
            let t = Double($0) / Double(samples)
            return CGPoint(x: start.x + offset.dx * t, y: start.y + offset.dy * t)
        }
    }

    /// A click at `point` (window coordinates). Not a timed step by itself: run it in `ticks`.
    func click(at point: CGPoint) {
        send(.leftMouseDown, at: point)
        send(.leftMouseUp, at: point)
    }

    /// Scrolls `scrollView` down by `dy` points per step over `samples` steps at 120 Hz; returns the clip
    /// view's origin before and after. A wheel event made in a test has no window or phase and a SwiftUI
    /// scroll view ignores it, so each step moves the clip view as a wheel tick does (`scroll(to:)` and
    /// `reflectScrolledClipView`), then the layout and display it forces: the lazy grid's cost is the same.
    func scroll(_ scrollView: NSScrollView, by dy: CGFloat, samples: Int = 120) async throws -> (before: CGFloat, after: CGFloat) {
        let clip = scrollView.contentView
        let before = clip.bounds.origin.y
        let lowest = max((scrollView.documentView?.frame.height ?? 0) - clip.bounds.height, 0)
        try await ticks(samples) { i in
            let y = min(max(before + dy * Double(i), 0), lowest)
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
            scrollView.reflectScrolledClipView(clip)
        }
        return (before, clip.bounds.origin.y)
    }

    /// Runs the accessibility action called `name` on the element called `identifier`, or on the first
    /// element inside it that has it (a custom action such as a grid cell's "Open"); false when there is
    /// no such element or action.
    @discardableResult func perform(_ name: String, on identifier: String) -> Bool {
        guard let node = Self.node(identifier, in: host), let action = Self.action(name, in: node) else { return false }
        if let handler = action.handler { return handler() }
        guard let target = action.target as? NSObject, let selector = action.selector else { return false }
        target.perform(selector, with: action)
        return true
    }

    /// The innermost scroll view under `point` (window coordinates).
    func scrollView(at point: CGPoint) -> NSScrollView? {
        var found: NSScrollView?
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView, scroll.convert(scroll.bounds, to: nil).contains(point) { found = scroll }
            view.subviews.forEach(walk)
        }
        walk(host)
        return found
    }

    /// A mouse event at `point` (window coordinates), sent through the window as AppKit sends a hand's.
    func send(_ kind: NSEvent.EventType, at point: CGPoint) {
        guard let event = NSEvent.mouseEvent(
            with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        else { Issue.record("no \(kind) event"); return }
        let keyCapable = window as? KeyCapableWindow
        keyCapable?.sendingMouse = true
        defer { keyCapable?.sendingMouse = false }
        window.sendEvent(event)
    }

    // MARK: Finding things

    /// The first `V` in the window's view tree, waiting up to two seconds for SwiftUI to make it.
    func first<V: NSView>(_ type: V.Type) async -> V? {
        for _ in 0..<100 {
            if let found = Self.find(type, in: host) { return found }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    static func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let match = view as? V { return match }
        return view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    /// The window-coordinate frame of the accessibility element called `identifier`, waiting up to two seconds.
    func element(_ identifier: String) async -> CGRect? {
        for _ in 0..<100 {
            if let frame = elementNow(identifier) { return frame }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    /// The window-coordinate frame of the accessibility element called `identifier` now; nil, without
    /// waiting, when there is none (a lazy list's row it never laid out).
    func elementNow(_ identifier: String) -> CGRect? {
        Self.frame(of: identifier, in: host).map { window.convertFromScreen($0) }
    }

    /// The window frame of the first element with `role` inside the element called `identifier` (a
    /// row's title text, which has no identifier of its own); nil when there is none.
    func element(_ role: NSAccessibility.Role, in identifier: String) -> CGRect? {
        func find(_ element: Any, _ depth: Int) -> AnyObject? {
            let node = element as AnyObject
            if depth > 0, (node.accessibilityRole?() ?? nil) == role { return node }
            guard depth < 8 else { return nil }
            for child in Self.children(of: node) {
                if let found = find(child, depth + 1) { return found }
            }
            return nil
        }
        guard let row = Self.node(identifier, in: host), let screen = find(row, 0)?.accessibilityFrame?() else { return nil }
        return window.convertFromScreen(screen)
    }

    /// The accessibility label of the element called `identifier`, the field a journey reads a probe by
    /// (XCUITest reads SwiftUI values as empty, #262); nil when there is no such element.
    func label(_ identifier: String) -> String? {
        Self.node(identifier, in: host)?.accessibilityLabel?() ?? nil
    }

    /// The accessibility role of the first element called `identifier`; nil when there is no such element.
    func role(_ identifier: String) -> NSAccessibility.Role? {
        Self.node(identifier, in: host)?.accessibilityRole?() ?? nil
    }

    /// The accessibility value of the element called `identifier` as text (a slider row's "42 px"); nil when
    /// there is no such element or it has no value.
    func value(_ identifier: String) -> String? {
        // The value is `Any?` (a slider's is a number); an AnyObject call would bridge it as a String and trap.
        guard let node = Self.node(identifier, in: host) as? NSObject,
              node.responds(to: Selector(("accessibilityValue")))
        else { return nil }
        return node.value(forKey: "accessibilityValue").map { "\($0)" }
    }

    /// The window point of `point` on an artboard `size` big drawn in `box` (window coordinates, so y up),
    /// `point` measured from the artboard's top left in its own units.
    func point(_ point: CGPoint, on size: CGSize, in box: CGRect) -> CGPoint {
        CGPoint(x: box.minX + point.x * box.width / size.width, y: box.maxY - point.y * box.height / size.height)
    }

    /// Every accessibility identifier in the window now, in tree order (for writing a scenario).
    func identifiers() -> [String] {
        var ids: [String] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ element: Any, _ depth: Int) {
            let node = element as AnyObject
            guard seen.insert(ObjectIdentifier(node)).inserted else { return }
            if let id = node.accessibilityIdentifier?() ?? nil, !id.isEmpty { ids.append(id) }
            guard depth < 60 else { return }
            for child in Self.children(of: node) { walk(child, depth + 1) }
        }
        walk(host, 0)
        return ids
    }

    /// Picks the segmented-control segment called `identifier` the way its click ends: it sets the selected
    /// segment and sends the control's action; false when there is no such segment. Never press a segment
    /// through accessibility here: NSSegmentedCell's press spins a nested event loop, and in a test process
    /// (which never runs NSApplication.run) that later ends the main run loop, so the process exits 0 in
    /// whichever test runs next, with no summary (#5883).
    @discardableResult func select(segment identifier: String) -> Bool {
        func controls(_ view: NSView) -> [NSSegmentedControl] {
            ((view as? NSSegmentedControl).map { [$0] } ?? []) + view.subviews.flatMap(controls)
        }
        guard let segment = Self.node(identifier, in: host), let cell = segment.accessibilityParent?() as AnyObject?,
              let control = controls(host).first(where: { $0.cell === cell }),
              let index = (0..<control.segmentCount).first(where: {
                  control.label(forSegment: $0) == segment.accessibilityLabel?()
              })
        else { return false }
        control.selectedSegment = index
        return control.sendAction(control.action, to: control.target)
    }

    /// `count` increments of the adjustable element called `identifier` (a slider, a scrub row), one per
    /// real 1/120 s, the way VoiceOver and XCUI adjust it; false when there is no such element.
    @discardableResult func adjust(_ identifier: String, steps count: Int) async throws -> Bool {
        guard let node = Self.node(identifier, in: host) else { return false }
        try await ticks(count) { _ in _ = node.accessibilityPerformIncrement?() }
        return true
    }

    private static func frame(of identifier: String, in host: NSView) -> CGRect? {
        node(identifier, in: host)?.accessibilityFrame?()
    }

    /// The first node called `identifier` under `element` in the accessibility tree, in tree order.
    /// SwiftUI's nodes answer the NSAccessibility methods informally, so they are read as AnyObject.
    private static func node(_ identifier: String, in element: Any) -> AnyObject? {
        var seen = Set<ObjectIdentifier>()
        func find(_ element: Any, _ depth: Int) -> AnyObject? {
            let node = element as AnyObject
            guard seen.insert(ObjectIdentifier(node)).inserted else { return nil }
            if (node.accessibilityIdentifier?() ?? nil) == identifier { return node }
            guard depth < 60 else { return nil }
            for child in children(of: node) {
                if let found = find(child, depth + 1) { return found }
            }
            return nil
        }
        return find(element, 0)
    }

    /// The custom action called `name` on `node`, else on the first element inside it that has it: a
    /// row made a container (`accessibilityElement(children: .contain)`) hands its actions to its children.
    private static func action(_ name: String, in node: AnyObject, depth: Int = 0) -> NSAccessibilityCustomAction? {
        if let own = ((node.accessibilityCustomActions?() ?? nil) ?? []).first(where: { $0.name == name }) { return own }
        guard depth < 8 else { return nil }
        for child in children(of: node) {
            if let found = action(name, in: child as AnyObject, depth: depth + 1) { return found }
        }
        return nil
    }

    /// An element's accessibility children, then, for a view, its subviews. A List's outline rows
    /// report no children to a test process (#3259, #3260), so what a row holds is reached through
    /// the row's views instead; a node met both ways is walked once.
    private static func children(of node: AnyObject) -> [Any] {
        ((node.accessibilityChildren?() ?? nil) ?? []) + ((node as? NSView)?.subviews ?? [])
    }

    /// The split views SwiftUI's columns use, outermost first: the sidebar's, then the inspector's.
    func splitViews() async -> [NSSplitView] {
        _ = await first(NSSplitView.self)
        var found: [NSSplitView] = []
        func walk(_ view: NSView) {
            if let split = view as? NSSplitView { found.append(split) }
            view.subviews.forEach(walk)
        }
        walk(host)
        return found
    }

    /// Drags `split`'s divider `index` by `offset` points over `samples` steps at 120 Hz; returns the
    /// pane after the divider's width before and after. NSSplitView tracks a divider drag in a modal loop
    /// inside mouseDown that pulls events from the app queue, which a test can't pace sample by sample,
    /// so each step moves the divider the way that loop does: setPosition(_:ofDividerAt:), through the
    /// split view's delegate constraints, then the layout and display it forces.
    func dragDivider(
        _ index: Int, of split: NSSplitView, by offset: CGFloat, samples: Int = 120
    ) async throws -> (before: CGFloat, after: CGFloat) {
        let panes = split.arrangedSubviews
        guard index + 1 < panes.count else {
            Issue.record("the split view has no divider \(index)")
            return (0, 0)
        }
        let size = { split.isVertical ? panes[index + 1].frame.width : panes[index + 1].frame.height }
        let start = split.isVertical ? panes[index + 1].frame.minX : panes[index + 1].frame.minY
        let before = size()
        try await ticks(samples) { i in
            split.setPosition(start - split.dividerThickness + offset * Double(i) / Double(samples), ofDividerAt: index)
        }
        return (before, size())
    }
}

/// Fails when `step` ran the window body more than `budget` times; `target` is where it should get to.
func expectBodies(
    _ step: RenderStep, atMost budget: Int, target: Int, sourceLocation: SourceLocation = #_sourceLocation
) {
    guard let bodies = step.bodies else { return }
    #expect(bodies <= budget, "\(step) (budget \(budget), target \(target))", sourceLocation: sourceLocation)
}

/// Fails when `step`'s p95 step time is over `budget` ms; `target` is where it should get to.
func expectP95(
    _ step: RenderStep, atMost budget: Double, target: Double, sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(step.p95 <= budget, "\(step) (budget \(budget) ms, target \(target) ms)", sourceLocation: sourceLocation)
}

/// An NSHostingView that counts its layout passes: one per SwiftUI update of the window.
/// A harness window's root: its view with the window's BodyTally in the environment, so the view's body
/// counters report to this window.
struct BodyTallied<Content: View>: View {
    var content: Content
    let tally: BodyTally

    var body: some View { content.environment(\.bodyTally, tally) }
}

final class CountingHostingView<Content: View>: NSHostingView<Content> {
    private(set) var layouts = 0
    /// Milliseconds spent in all the layout passes.
    private(set) var layoutTime = 0.0
    /// Milliseconds of the longest layout pass, timed steps or not (an async landing lays out between steps).
    var longestLayout = 0.0

    override func layout() {
        layouts += 1
        let clock = ContinuousClock()
        let began = clock.now
        super.layout()
        let ms = Double((clock.now - began) / .microseconds(1)) / 1000
        layoutTime += ms
        longestLayout = Swift.max(longestLayout, ms)
    }
}

/// The harness never starts a system drag. A drag over a `.draggable` view makes SwiftUI call
/// `NSView.beginDraggingSession`, whose real session starts on the next run-loop turn and then blocks the main
/// thread until a mouse-up comes from the window server, which a test process never gets: it froze the next test
/// that turned the run loop, past every time limit (#2971). And ending one with a posted mouse-up left the test
/// process's main run loop to return, so it exited 0 mid-run. So, once the first harness window opens, the method
/// is swapped for one that counts the call in `begun` and hands back an idle session that never starts. A step's
/// cost is measured up to the drag's start; whether a drop lands is a journey's to prove.
@MainActor enum DragSessions {
    static var begun = 0
    static let faked: Void = {
        let begin = #selector(NSView.beginDraggingSession(with:event:source:))
        let fake = #selector(NSView.harnessBeginDraggingSession(with:event:source:))
        guard let original = class_getInstanceMethod(NSView.self, begin),
            let replacement = class_getInstanceMethod(NSView.self, fake)
        else {
            Issue.record("NSView has no beginDraggingSession to replace")
            return
        }
        method_exchangeImplementations(original, replacement)
    }()
}

extension NSView {
    /// Swapped in for `beginDraggingSession(with:event:source:)` by `DragSessions.faked`: counts the call and
    /// returns a session that was never begun.
    @objc fileprivate func harnessBeginDraggingSession(
        with items: [NSDraggingItem], event: NSEvent, source: any NSDraggingSource
    ) -> NSDraggingSession {
        DragSessions.begun += 1
        return NSDraggingSession()
    }
}
