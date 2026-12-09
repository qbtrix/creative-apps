// UpdateWork.swift: the app-side time of one gesture update, for the real-perf journeys (#6373 box 3b, #6462). A
// probe sample on `ruler-scrub`, `canvas-drag` or a slider's series runs to the next main-actor turn, so under
// XCUITest it also counts the queued accessibility and event work in front of that turn. `UpdateWork.record` adds
// two samples timed from the handler's start, which leave that queue out:
// - `<series>.work`: the handler plus the main run loop's next beforeWaiting pass, first observer to last.
// - `<series>.commit`: the handler plus every observer pass (entry, beforeWaiting, exit) up to and including the
//   first beforeWaiting or exit pass. In the running app the update cycle lays out and commits at the loop's
//   entry, before `.work`'s pass; Core Animation's own observer commits on beforeWaiting or exit. So this span
//   runs to the commit that shows the step, wherever it lands, and skips the sources and blocks between passes.
// Each sample's `shownAt` is its start plus the span, so Journey.health gates it like any other series. Main thread
// only; every observer removes itself once its sample is recorded.
import Foundation

@MainActor enum UpdateWork {
    /// The series a step's own work records under.
    static func series(_ series: String) -> String { series + ".work" }

    /// The series a step's work up to its Core Animation commit records under.
    static func commitSeries(_ series: String) -> String { series + ".commit" }

    /// Records the update of `series` whose handler began at `start` and returns now.
    static func record(_ series: String, start: Double, into record: @escaping @MainActor @Sendable (ProbeSample) -> Void) {
        let handler = max(ProcessInfo.processInfo.systemUptime - start, 0)
        let pass = PassStart()
        let activity = CFRunLoopActivity.beforeWaiting.rawValue
        let first = CFRunLoopObserverCreateWithHandler(nil, activity, false, CFIndex.min) { _, _ in
            pass.time = ProcessInfo.processInfo.systemUptime
        }
        let last = CFRunLoopObserverCreateWithHandler(nil, activity, false, CFIndex.max) { _, _ in
            let span = handler + max(ProcessInfo.processInfo.systemUptime - (pass.time ?? start), 0)
            MainActor.assumeIsolated {
                record(ProbeSample(series: Self.series(series), eventTime: start, shownAt: start + span))
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), first, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), last, .commonModes)
        recordCommit(series, start: start, handler: handler, into: record)
    }

    /// `<series>.commit`: sums the observer passes after the handler until a beforeWaiting or exit pass ends.
    private static func recordCommit(_ series: String, start: Double, handler: Double,
                                     into record: @escaping @MainActor @Sendable (ProbeSample) -> Void) {
        let pass = PassStart()
        pass.span = handler
        let activities = CFRunLoopActivity([.entry, .beforeWaiting, .exit]).rawValue
        let first = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.min) { _, _ in
            pass.time = ProcessInfo.processInfo.systemUptime
        }
        let last = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.max) { observer, activity in
            pass.span += max(ProcessInfo.processInfo.systemUptime - (pass.time ?? start), 0)
            guard activity != .entry else { return }
            CFRunLoopObserverInvalidate(observer)
            if let first { CFRunLoopObserverInvalidate(first) }
            MainActor.assumeIsolated {
                record(ProbeSample(series: Self.commitSeries(series), eventTime: start, shownAt: start + pass.span))
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), first, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), last, .commonModes)
    }

    /// When the current observer pass began; nil until its first observer runs.
    private final class PassStart: @unchecked Sendable {
        var time: Double?
        var span = 0.0  // `.commit`'s total so far
    }
}
