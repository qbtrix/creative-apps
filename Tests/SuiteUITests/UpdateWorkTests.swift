// UpdateWorkTests.swift: the app-side series of one gesture update (#6462). `<series>.commit` runs from the
// handler to the Core Animation commit that shows it: it counts the run loop's observer passes up to and including
// the first beforeWaiting or exit pass, so a commit the update cycle runs at the loop's entry counts, and the
// sources and blocks between passes (where XCUITest's own queries run) don't. A slider step reports the same
// app-side series as a canvas drag, timed from its handler, not from the event's timestamp. Structure only: the
// spans are compared with work the test itself puts in a pass or between passes, never with a budget. macOS only.
import Foundation
@testable import SuiteUI
import Testing

@MainActor @Suite struct UpdateWorkTests {
    private static let now = { ProcessInfo.processInfo.systemUptime }

    /// Runs the main run loop once without waiting: an entry pass and an exit pass, no beforeWaiting.
    private func spin() { _ = CFRunLoopRunInMode(.defaultMode, 0, true) }

    @Test func aCommitSampleLandsOnAnExitPassWithNoBeforeWaiting() {
        var samples: [ProbeSample] = []
        let start = Self.now()
        UpdateWork.record("step", start: start, into: { samples.append($0) })
        spin()
        let commits = samples.filter { $0.series == UpdateWork.commitSeries("step") }
        #expect(commits.count == 1)
        #expect(commits.first?.eventTime == start)
        #expect(samples.allSatisfy { $0.shownAt >= $0.eventTime })
        spin()
        #expect(samples.filter { $0.series == UpdateWork.commitSeries("step") }.count == 1, "the observers are one-shot")
    }

    @Test func aCommitAtTheLoopsEntryCountsAndBlocksBetweenPassesDont() {
        var samples: [ProbeSample] = []
        let inEntry = 0.03, inBlock = 0.2
        let entry = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.entry.rawValue, false, 0) { _, _ in
            Thread.sleep(forTimeInterval: inEntry)  // as the update cycle's commit at the loop's entry
        }
        UpdateWork.record("step", start: Self.now(), into: { samples.append($0) })
        CFRunLoopAddObserver(CFRunLoopGetMain(), entry, .commonModes)
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue) {
            Thread.sleep(forTimeInterval: inBlock)  // as an XCUITest query queued between passes
        }
        spin()
        let span = samples.first { $0.series == UpdateWork.commitSeries("step") }.map { $0.shownAt - $0.eventTime }
        #expect((span ?? 0) >= inEntry, "the entry pass's commit was left out: \(span ?? -1) s")
        #expect((span ?? .infinity) < inBlock, "the block between passes was counted: \(span ?? -1) s")
    }

    @Test func aSliderStepReportsItsAppSideSeriesFromTheHandler() async throws {
        var samples: [ProbeSample] = []
        let probe = ScrubProbe { samples.append($0) }
        let eventTime = Self.now() - 1, start = Self.now()  // the event sat a second in the queue
        probe.report(ScrubProbe.barSeries, eventTime: eventTime, start: start)
        for _ in 0..<200 where samples.count < 3 { try await Task.sleep(for: .milliseconds(5)) }
        let bar = ScrubProbe.barSeries
        #expect(samples.first { $0.series == bar }?.eventTime == eventTime, "the round trip starts at the event")
        #expect(samples.first { $0.series == UpdateWork.series(bar) }?.eventTime == start)
        #expect(samples.first { $0.series == UpdateWork.commitSeries(bar) }?.eventTime == start)
        #expect(samples.count == 3)
    }
}
