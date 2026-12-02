// ScrubKeyMonitorTests.swift: which key-downs a focused ScrubField takes ahead
// of the menu bar (ScrubKeyMonitor). Flare's J7 lost → to Animate > Next Frame,
// a bare → menu item, so the Rotation bar never stepped. A field that doesn't
// hold the keys keeps no handler: the handler holds the field, and the field's
// state holds the monitor, so a kept one never freed the field's callbacks or
// what they captured (a window's document). macOS only.
import AppKit
import SwiftUI
@testable import SuiteUI
import Testing

@MainActor @Suite struct ScrubKeyMonitorTests {
    private func press(_ special: NSEvent.SpecialKey?, _ characters: String? = nil, _ flags: NSEvent.ModifierFlags = [])
        -> ScrubKeyMonitor.Press?
    {
        ScrubKeyMonitor.press(for: special, characters: characters, flags: flags)
    }

    /// →, ←, Home, End and Space, which Flare's menu binds bare, are the field's; so are ↑ and ↓.
    @Test func theFieldTakesItsKeysBareAndWithShiftOrOption() {
        #expect(press(.rightArrow, nil, [.function, .numericPad]) == .step(.increment, shift: false, option: false))
        #expect(press(.leftArrow) == .step(.decrement, shift: false, option: false))
        #expect(press(.upArrow, nil, .shift) == .step(.increment, shift: true, option: false))
        #expect(press(.rightArrow, nil, .option) == .step(.increment, shift: false, option: true))
        #expect(press(.home) == .step(.home, shift: false, option: false))
        #expect(press(.end) == .step(.end, shift: false, option: false))
        #expect(press(nil, " ") == .type)
    }

    /// ⌘ and ⌃ keys stay the menu's, and keys the field doesn't use pass on.
    @Test func commandControlAndOtherKeysPassOn() {
        #expect(press(.rightArrow, nil, .command) == nil)
        #expect(press(.leftArrow, nil, [.control, .function]) == nil)
        #expect(press(nil, " ", .command) == nil)
        #expect(press(nil, "k") == nil)
        #expect(press(.tab, "\t") == nil)
        #expect(press(.carriageReturn, "\r") == nil, "Return stays a sheet's default button's")
    }

    /// What a field's `onChange` holds on to; in an app, its window's document.
    private final class Held {}

    /// A hosted field that never had the keys: once its hosting view is gone, so is what its callback captured.
    @Test func aFieldWithoutTheKeysKeepsNothingAliveOnceItsViewIsGone() async {
        weak var held: Held?
        do {
            let state = Held()
            held = state
            let host = NSHostingView(rootView: ScrubField("Size", value: 4, in: 0...10, onChange: { [state] _ in _ = state }))
            host.frame = CGRect(x: 0, y: 0, width: 200, height: 40)
            host.layoutSubtreeIfNeeded()
            // The body has run: the field made its monitor.
            _ = host.fittingSize
        }
        for _ in 0..<50 where held != nil {
            autoreleasepool { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
            await Task.yield()
        }
        #expect(held == nil, "the field's key handler still holds the field and its callbacks")
    }
}
