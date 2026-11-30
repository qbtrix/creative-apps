// DesignInspectorText.swift: the Text section of Design's inspector, shown
// after Fill for every selected layer (style-rows, SR-t). Family is a
// picker over the system's font families, Size a scrub field (1...1000 pt),
// Weight, Alignment and Width chips, each chip identified `<row id>.<title>`
// (Width switches the box between auto width and fixed width, #3337;
// switching to auto keeps the width until the next edit measures the text). Every row reads the style the selected text
// layers share (`sharedTextStyle`), or "Mixed" when they differ, and each
// change is one `.setStyle(.textStyle(...))`, one "Change Text Style" step
// that sets only the text layers. Size commits on Return, on focus loss, on
// an arrow key and at the end of a drag, never per drag sample (rule 1;
// DW-b's live preview replaces the wait). The rows are disabled with the
// Model's `styleHelp(.textStyle)` as their tooltip and as a hint line ("A
// isn't a text layer."). Values in, intents out. Below them, while a text
// layer is selected, SuiteUI's TextStyleRows (text-style TS-3) over the
// layer's style as the kernel's TextStyle, the font picker listing this
// Mac's families; disabled with `textStylesHelp` until TS-8 routes their
// intents to Design's text commands, when they replace the rows above.
// Both font lists come from `DesignFontLists.shared`, which DesignApp warms
// off the main thread at launch: built at first display, they cost 135 ms
// of a gesture's first step (#6373 box 3e).
import AppKit
import CoreText
import DesignModel
import SuiteKernel
import SuiteModel
import SuiteShell
import SuiteUI
import SwiftUI
import Synchronization

/// Whether the Size field is mid-drag, and the size it will commit when the drag ends.
/// Not observed, so a drag sample writes nothing SwiftUI watches.
@MainActor final class TextSizeScrub {
    var dragging = false
    var pending: Double?
}

/// The text inspector's font lists, built once. `warm()` builds them off the main thread at launch; a read
/// before that finishes waits for it (or builds them itself when nothing warmed them).
final class DesignFontLists: Sendable {
    /// The Family picker's names ("System" first, then this Mac's visible families) and the shared rows'
    /// families with their faces; `builtOnMainThread` says where they were built.
    struct Lists: Sendable {
        let names: [String], families: [FontFamily], builtOnMainThread: Bool
    }

    static let shared = DesignFontLists()
    private let built = Mutex<Lists?>(nil)

    /// The lists, built on first read; the lock is held while building so two readers never build twice.
    var lists: Lists {
        built.withLock { stored in
            if let stored { return stored }
            let names = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
            let made = Lists(names: ["System"] + names, families: FontCatalog().families(),
                             builtOnMainThread: Thread.isMainThread)
            stored = made
            return made
        }
    }

    /// Builds the lists on a background thread; the task ends when they're built.
    @discardableResult func warm() -> Task<Void, Never> {
        Task.detached(priority: .utility) { _ = self.lists }
    }
}

/// The selected layers' Text section: Family, Size, Weight, Alignment and Width.
struct DesignInspectorText: View {
    let model: DesignWorkspace
    let perform: DesignPerform
    @State private var scrub = TextSizeScrub()

    static let weights: [InspectorOption<Int>] = [
        (100, "Thin"), (200, "Extra Light"), (300, "Light"), (400, "Regular"), (500, "Medium"),
        (600, "Semibold"), (700, "Bold"), (800, "Heavy"), (900, "Black"),
    ].map { InspectorOption(id: $0.0, title: $0.1) }

    static let alignments: [InspectorOption<DesignTextAlignment>] = [
        InspectorOption(id: .leading, title: "Left"), InspectorOption(id: .center, title: "Center"),
        InspectorOption(id: .trailing, title: "Right"),
    ]

    /// The width modes: an auto-width box grows with its text, a fixed-width one wraps (#3337).
    static let widthModes: [InspectorOption<Bool>] = [
        InspectorOption(id: false, title: "Auto width"), InspectorOption(id: true, title: "Fixed width"),
    ]


    /// The style every selected text layer shares, or nil ("Mixed") when they differ. With no text
    /// layer selected the rows show the default style, disabled with the reason.
    var style: DesignTextStyle? {
        model.selectedNodes.contains { $0.kind == .text } ? model.sharedTextStyle : .default
    }

    /// Why the rows can't edit the selection, or nil when they can.
    var help: String? { model.styleHelp(.textStyle) }

    var body: some View {
        let help = self.help
        let style = self.style
        InspectorSection("Text") {
            VStack(alignment: .leading, spacing: SuiteSpacing.xs) {
                familyRow(style, help: help)
                InspectorRow("Size") {
                    if let style {
                        ScrubField("Font size", value: style.size, in: 1...1000, step: 1, unit: "pt", decimals: 0) {
                            sizeChanged($0, in: scrub)
                        }
                        .onPointerDrag(moved: { scrub.dragging = true }, ended: { sizeDragEnded(in: scrub) })
                        .disabled(help != nil)
                        .help(help ?? "")
                        .suiteControl(id: DesignControlID.inspectorTextSize, enabled: help == nil, reason: help)
                    } else {
                        mixed(help, id: DesignControlID.inspectorTextSize)
                    }
                }
                chipsRow("Weight", options: Self.weights, selected: style?.weight, help: help,
                         id: DesignControlID.inspectorTextWeight) { weight in
                    commit { $0.weight = weight }
                }
                chipsRow("Alignment", options: Self.alignments, selected: style?.alignment, help: help,
                         id: DesignControlID.inspectorTextAlignment) { alignment in
                    commit { $0.alignment = alignment }
                }
                chipsRow("Width", options: Self.widthModes, selected: style.map { $0.fixedWidth == true }, help: help,
                         id: DesignControlID.inspectorTextWidth) { fixed in
                    commit { $0.fixedWidth = fixed }
                }
                if let help { InspectorNote(help) }
                if let kernel = textStyle {
                    TextStyleRows(style: kernel, families: DesignFontLists.shared.lists.families, help: Self.textStylesHelp) { _ in }
                }
            }
        }
    }

    /// Why the shared text style rows can't act yet: their intents reach Design's text commands in TS-8.
    nonisolated static let textStylesHelp = "Text styles aren't connected in this window yet."


    /// The selected text layers' style as the kernel's (the first text layer's when mixed); nil with no text layer.
    var textStyle: TextStyle? {
        guard let first = model.selectedNodes.first(where: { $0.kind == .text }) else { return nil }
        return Self.kernelStyle(model.sharedTextStyle ?? first.textStyle)
    }

    /// Design's text style as the kernel's: same family, weight, size and alignment; black, line height 1.2, no
    /// tracking, which Design doesn't store yet.
    nonisolated static func kernelStyle(_ style: DesignTextStyle) -> TextStyle {
        var kernel = TextStyle.standard
        kernel.family = style.family
        kernel.weight = style.weight
        kernel.size = style.size
        switch style.alignment {
        case .leading: kernel.paragraph.alignment = .leading
        case .center: kernel.paragraph.alignment = .center
        case .trailing: kernel.paragraph.alignment = .trailing
        }
        return kernel
    }

    /// The Family picker; a mixed selection shows "Mixed" until a family is picked.
    private func familyRow(_ style: DesignTextStyle?, help: String?) -> some View {
        let current = style?.family ?? ""
        var names = DesignFontLists.shared.lists.names
        if !current.isEmpty, !names.contains(current) { names.insert(current, at: 0) }
        let options = (current.isEmpty ? [InspectorOption(id: "", title: "Mixed")] : [])
            + names.map { InspectorOption(id: $0, title: $0) }
        return InspectorPickerRow("Family", options: options, selection: current) { family in
            if !family.isEmpty { commit { $0.family = family } }
        }
        // The id is the menu's: on the whole row it lands on the "Family" label first, which a click doesn't open.
        .menuIdentifier(DesignControlID.inspectorTextFamily)
        .disabled(help != nil)
        .help(help ?? "")
        .accessibilityValue(Text(verbatim: style?.family ?? "Mixed"))
        .suiteControl(id: DesignControlID.inspectorTextFamily, enabled: help == nil, reason: help, identifies: false)
    }

    /// A label over a chip group; the group is one container carrying `id`, each chip `<id>.<its title, dashed>`
    /// ("design.inspector.text-width.auto-width").
    private func chipsRow<ID: Hashable & Sendable>(
        _ label: String, options: [InspectorOption<ID>], selected: ID?, help: String?, id: String,
        onSelect: @escaping @MainActor (ID) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: SuiteSpacing.xs) {
            HStack(spacing: SuiteSpacing.xs) {
                Text(label).font(SuiteFont.inspectorLabel).foregroundStyle(SuiteColor.textSecondary)
                if selected == nil {
                    Text("Mixed").font(SuiteFont.inspectorValue).foregroundStyle(SuiteColor.secondaryText)
                }
            }
            ChoiceChips(options: options.map { Self.identified($0, in: id) }, selected: selected, onSelect: onSelect)
                .disabled(help != nil)
                .help(help ?? "")
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
                .suiteControl(id: id, enabled: help == nil, reason: help)
        }
    }

    /// `option` with its chip's identifier in the row `id`.
    nonisolated static func identified<ID>(_ option: InspectorOption<ID>, in id: String) -> InspectorOption<ID> {
        let name = option.title.lowercased().replacingOccurrences(of: " ", with: "-")
        return InspectorOption(id: option.id, title: option.title, identifier: "\(id).\(name)")
    }

    /// A Size row whose values differ: plain text, still listed as the row's control.
    private func mixed(_ help: String?, id: String) -> some View {
        Text("Mixed")
            .font(SuiteFont.inspectorValue)
            .foregroundStyle(SuiteColor.secondaryText)
            .help(help ?? "")
            .accessibilityLabel("Size")
            .suiteControl(id: id, enabled: help == nil, reason: help)
    }

    /// The Size field's change: kept for the end of a drag, else committed now (Return, focus loss, arrows).
    func sizeChanged(_ size: Double, in scrub: TextSizeScrub) {
        if scrub.dragging { scrub.pending = size } else { commit { $0.size = size } }
    }

    /// The end of a Size drag: commits the last size it reached, once.
    func sizeDragEnded(in scrub: TextSizeScrub) {
        scrub.dragging = false
        guard let size = scrub.pending else { return }
        scrub.pending = nil
        commit { $0.size = size }
    }

    /// One change to the shared style (or, when mixed, the first text layer's) as its own step.
    func commit(_ change: (inout DesignTextStyle) -> Void) {
        var changed = style ?? model.selectedNodes.first { $0.kind == .text }?.textStyle ?? .default
        change(&changed)
        perform(.setStyle(.textStyle(changed)))
        perform(.endEditRun)
    }
}
