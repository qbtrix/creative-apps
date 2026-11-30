// DesignFontListsTests.swift: the text inspector's font lists are built off
// the main thread when warmed, so the first text selection during a gesture
// doesn't build them on the main thread (#6373 box 3e: 135 ms of the first
// keyed-move step was `families` built at display). A fresh DesignFontLists
// stands in for the shared one, which other suites in this process read.
#if canImport(AppKit)
import Testing

@testable import DesignApp

@Suite struct DesignFontListsTests {
    @Test func warmBuildsTheListsOffTheMainThread() async {
        let fonts = DesignFontLists()
        await fonts.warm().value
        let lists = await MainActor.run { fonts.lists }  // the inspector's read at display
        #expect(!lists.builtOnMainThread)
        #expect(lists.names.first == "System")
        #expect(!lists.families.isEmpty)
    }

    @MainActor @Test func aColdReadAtDisplayBuildsOnTheMainThread() {
        #expect(DesignFontLists().lists.builtOnMainThread)
    }
}
#endif
