// UpdateWorkTests.swift: what UpdateWork times for one gesture step (#6462). The main run loop's commit pass
// (beforeWaiting observers, where AppKit lays out and Core Animation commits) is stood in for by an observer
// that busy-waits 20 ms. A step whose handler runs before the pass, and one whose handler runs inside the pass
// ahead of that layout (a SwiftUI gesture delivered in its update), both get a `.frame` sample that holds the
// 20 ms, and a `.work` sample that holds only the handler. macOS only.
#if canImport(AppKit)
import Foundation
@testable import SuiteUI
import Testing

@MainActor @Suite(.serialized) struct UpdateWorkTests {
    static let layout = 0.020

    /// A one-shot beforeWaiting observer at `order`; runs `body` once on the main run loop's next pass.
    static func once(order: CFIndex, _ body: @escaping @MainActor () -> Void) {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, order) { _, _ in
            MainActor.assumeIsolated { body() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// A busy wait of `seconds`: the stand-in for a layout pass.
    static func spin(_ seconds: Double) {
        let end = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < end {}
    }

    static func samples(_ step: (@escaping @MainActor @Sendable (ProbeSample) -> Void) -> Void) async throws -> [ProbeSample] {
        let box = Box()
        step { box.samples.append($0) }
        CFRunLoopWakeUp(CFRunLoopGetMain())
        for _ in 0..<200 where box.samples.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        return box.samples
    }

    @MainActor final class Box { var samples: [ProbeSample] = [] }

    static func span(_ samples: [ProbeSample], _ series: String) -> Double? {
        samples.first { $0.series == series }.map { $0.shownAt - $0.eventTime }
    }

    @Test func aHandlerBeforeThePassCountsItsLayoutInFrameAndNotInWork() async throws {
        UpdateWork.install()
        let samples = try await Self.samples { record in
            let start = ProcessInfo.processInfo.systemUptime
            UpdateWork.record("step", start: start, into: record)
            Self.once(order: 0) { Self.spin(Self.layout) }
        }
        let frame = try #require(Self.span(samples, UpdateWork.frameSeries("step")), "no .frame sample in \(samples)")
        let work = try #require(Self.span(samples, UpdateWork.series("step")), "no .work sample in \(samples)")
        #expect(frame >= Self.layout, "the step's frame took \(frame) s, less than its \(Self.layout) s layout")
        #expect(work < Self.layout, "the handler-only .work took \(work) s, so it counted the layout")
    }

    @Test func aHandlerInsideThePassCountsTheLayoutAfterItInThatPass() async throws {
        UpdateWork.install()
        let samples = try await Self.samples { record in
            Self.once(order: 0) { UpdateWork.record("step", start: ProcessInfo.processInfo.systemUptime, into: record) }
            Self.once(order: 1) { Self.spin(Self.layout) }
        }
        let frame = try #require(Self.span(samples, UpdateWork.frameSeries("step")), "no .frame sample in \(samples)")
        #expect(frame >= Self.layout, "a step handled in the commit pass timed \(frame) s, missing the \(Self.layout) s layout after it")
    }
}
#endif
