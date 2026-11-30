// UpdateWork.swift: the app-side time of one gesture update, for the real-perf journeys (#6373 box 3b). A probe
// sample on `ruler-scrub` or `canvas-drag` runs to the next main-actor turn, so under XCUITest it also counts the
// queued accessibility and event work in front of that turn. `UpdateWork.record` adds a `<series>.work` sample
// whose span is only the update's own cost: the handler, from its event to its return, plus the main run loop's
// next commit pass (its beforeWaiting observers, first to last, where SwiftUI lays out and Core Animation commits).
// The sample's `shownAt` is `eventTime` plus that span, so Journey.health gates it like any other series. Main
// thread only; both observers are one-shot.
import Foundation

@MainActor enum UpdateWork {
    /// The series a step's own work records under.
    static func series(_ series: String) -> String { series + ".work" }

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
    }

    /// When the commit pass began; nil until its first observer runs.
    private final class PassStart: @unchecked Sendable { var time: Double? }
}
