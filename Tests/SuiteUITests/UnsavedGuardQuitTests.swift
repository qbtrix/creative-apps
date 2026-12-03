// UnsavedGuardQuitTests.swift: Quit through SuiteUI's unsaved guard (`UnsavedGuard.quit`), the walk Halo's and
// Flare's `applicationShouldTerminate` run over every guarded window. Each dirty window asks in turn, in the
// order given; a clean one is skipped; Cancel or a Save that doesn't land stops the quit at that window and
// asks no further; Don't Save or a landed Save goes on. The sheet is a fake answerer (`UnsavedHooks.ask`) and
// there is no window, so no window server is needed.
import AppKit
import SuiteKernel
import Testing

@testable import SuiteUI

/// One window's document: its name, dirty flag, the answer it gives and whether its save lands.
@MainActor private final class QuitDoc {
    let name: String
    var dirty: Bool
    var answer: UnsavedPrompt.Answer
    var saveLands = true
    /// The names asked, shared by every document in one quit.
    let asked: QuitLog

    init(_ name: String, dirty: Bool = true, answer: UnsavedPrompt.Answer = .dontSave, log: QuitLog) {
        self.name = name; self.dirty = dirty; self.answer = answer; asked = log
    }

    var hooks: UnsavedHooks {
        var hooks = UnsavedHooks(
            idPrefix: "fake", documentName: { self.name }, isDirty: { self.dirty },
            save: {
                if self.saveLands { self.dirty = false }
                return self.saveLands
            })
        hooks.ask = { name, _, _ in
            self.asked.names.append(name)
            return self.answer
        }
        return hooks
    }
}

@MainActor private final class QuitLog { var names: [String] = [] }

@MainActor
@Suite struct UnsavedGuardQuitTests {
    @Test func everyDirtyWindowAsksInTurnAndQuits() async {
        let log = QuitLog()
        let docs = [QuitDoc("A", log: log), QuitDoc("B", dirty: false, log: log), QuitDoc("C", answer: .save, log: log)]
        #expect(await UnsavedGuard.quit(docs.map { ($0.hooks, nil) }))
        #expect(log.names == ["A", "C"], "asked \(log.names)")
        #expect(!docs[2].dirty, "Save on Quit didn't save")
    }

    @Test func cancelStopsTheQuitThere() async {
        let log = QuitLog()
        let docs = [QuitDoc("A", answer: .cancel, log: log), QuitDoc("B", log: log)]
        #expect(await !UnsavedGuard.quit(docs.map { ($0.hooks, nil) }), "Cancel let the app quit")
        #expect(log.names == ["A"], "asked past a Cancel: \(log.names)")
    }

    @Test func aSaveThatFailsStopsTheQuit() async {
        let log = QuitLog()
        let doc = QuitDoc("A", answer: .save, log: log)
        doc.saveLands = false
        #expect(await !UnsavedGuard.quit([(doc.hooks, nil)]), "a failed save let the app quit")
    }

    @Test func nothingDirtyQuitsUnasked() async {
        let log = QuitLog()
        #expect(await UnsavedGuard.quit([(QuitDoc("A", dirty: false, log: log).hooks, nil)]))
        #expect(log.names.isEmpty)
    }
}
