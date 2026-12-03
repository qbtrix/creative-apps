// UpdateWork.swift: the app-side time of one gesture update, for the real-perf journeys (#6373 box 3b, #6462). A
// probe sample on `ruler-scrub`, `canvas-drag` or a slider's series runs to the next main-actor turn, so under
// XCUITest it also counts the queued accessibility and event work in front of that turn. `UpdateWork.record` adds
// two samples that leave that queue out:
//   - `<series>.work`: the handler alone, from its start to its return.
//   - `<series>.frame`: the handler plus the main run loop's commit pass that shows it (its beforeWaiting and exit
//     observers, first to last, where AppKit lays out NSHostingView and Core Animation commits). A handler that
//     runs inside a pass (a SwiftUI gesture delivered during its update) counts the rest of that pass, the layout
//     its change forces; one that runs between passes counts the whole next pass.
// Each sample's `shownAt` is `eventTime` plus its span, so Journey.health gates it like any other series. The two
// pass observers are installed once per process, on the first recorder (SuiteProbeRecorder) or record, and stay:
// observers added during a pass run only from the next one, so one-shot observers missed the in-pass case.
// Main thread only.
import Foundation

@MainActor enum UpdateWork {
    /// The series a step's handler alone records under.
    static func series(_ series: String) -> String { series + ".work" }
    /// The series a step's handler plus its commit pass records under.
    static func frameSeries(_ series: String) -> String { series + ".frame" }

    /// Records the update of `series` whose handler began at `start` and returns now.
    static func record(_ series: String, start: Double, into record: @escaping @MainActor @Sendable (ProbeSample) -> Void) {
        install()
        let now = ProcessInfo.processInfo.systemUptime
        pending.append(Step(series: series, start: start, handled: now, inPass: inPass, record: record))
    }

    /// Adds the pass observers to the main run loop; once.
    static func install() {
        guard !installed else { return }
        installed = true
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let first = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.min) { _, _ in
            MainActor.assumeIsolated {
                passStart = ProcessInfo.processInfo.systemUptime
                inPass = true
            }
        }
        let last = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.max) { _, _ in
            MainActor.assumeIsolated { endPass() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), first, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), last, .commonModes)
    }

    private struct Step {
        let series: String, start: Double, handled: Double, inPass: Bool
        let record: @MainActor @Sendable (ProbeSample) -> Void
    }

    private static var installed = false
    private static var inPass = false
    private static var passStart = 0.0
    private static var pending: [Step] = []

    /// The pass that shows every pending step has ended: record each one's work and frame.
    private static func endPass() {
        inPass = false
        guard !pending.isEmpty else { return }
        let end = ProcessInfo.processInfo.systemUptime, steps = pending
        pending = []
        for step in steps {
            let handler = max(step.handled - step.start, 0)
            let pass = max(end - (step.inPass ? step.handled : max(passStart, step.handled)), 0)
            step.record(ProbeSample(series: series(step.series), eventTime: step.start, shownAt: step.start + handler))
            step.record(ProbeSample(series: frameSeries(step.series), eventTime: step.start, shownAt: step.start + handler + pass))
        }
    }
}
