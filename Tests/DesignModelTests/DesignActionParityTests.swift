// DesignActionParityTests.swift (#6454): every action Design's toolbar, tool palette and menu bar offer is a command
// the CLI and MCP can run, or says why not. The table holds one row per action: `command` names its
// DesignWorkspace.catalog id, `pending` names the issue that will add one, `uiOnly` says why it changes nothing in
// the document. The toolbar and palette come from their enums; the menu items are read from Sources/DesignApp: each
// `menu.item("<id>"` and `.spec("<id>")` (anywhere in the app), each Object item from `DesignMenuState.objectID`, the
// two CopyAsMenu items, and each plain `Button("<title>"` / `Toggle("<title>"` in the menu bar's files. A test fails
// when an action has no row, a `command` row names an id the catalog lacks, a `menu.item` takes an id this file can't
// read, or the `pending` plus `uiOnly` rows outgrow `ceiling`, a ratchet that only comes down. Inspector controls and
// the other apps come later. Runs on Linux and macOS.
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import Testing
@testable import DesignModel

struct DesignActionParityTests {
    enum Parity: Equatable {
        case command(String)
        case pending(issue: Int)
        case uiOnly(String)
    }

    /// The window toolbar, by its item's identifier.
    static let toolbar: [String: Parity] = [
        "design.bar.new": .command("file.new"),
        "design.bar.open": .command("file.open"),
        "design.bar.save": .command("file.save"),
        "design.bar.undo": .command("edit.undo"),
        "design.bar.redo": .command("edit.redo"),
        "design.bar.history": .uiOnly("Shows the window's History panel; history.read lists its steps."),
        "design.bar.zoom-out": .command("view.zoom-out"),
        "design.bar.fit": .command("view.fit"),
        "design.bar.zoom-in": .command("view.zoom-in"),
    ]

    /// The menu bar (and the other catalog-built items), by the id the source names, or a plain item's title.
    static let menu: [String: Parity] = {
        var rows: [String: Parity] = [
            "Close": .uiOnly("Closes the window."),
            "Snap to Layers": .uiOnly("A preference for canvas drags; changes nothing in the document."),
            "view.history": .uiOnly("Shows or hides the window's History panel."),
            "view.timeline": .uiOnly("Shows or hides the window's timeline lanes."),
            "animate.play-pause": .uiOnly("Drives the window's player; time.playhead moves the playhead."),
            "animate.stop": .uiOnly("Drives the window's player; time.playhead moves the playhead."),
        ]
        for id in [
            "file.new", "file.open", "file.save", "file.save-as", "file.export", "edit.undo", "edit.redo", "edit.delete",
            "edit.duplicate", "edit.copy-as", "edit.paste-as-image", "select.enter-group", "select.exit-group", "page.add",
            "page.rename", "page.delete", "object.group", "object.ungroup", "transform.flip", "transform.rotate",
            "keyframe.set", "keyframe.remove", "view.zoom-in", "view.zoom-out", "view.fit", "view.zoom-to-selection",
        ] { rows[id] = .command(id) }
        for title in DesignArrangeStep.allCases.map(\.title) + DesignAlignEdge.allCases.map(\.title) + DesignDistributeAxis.allCases.map(\.title) {
            let id = DesignMenuState.objectID(title)
            rows[id] = .command(id)
        }
        return rows
    }()

    /// The most `pending` plus `uiOnly` rows there may be. Lower it when a row becomes a command; never raise it.
    static let ceiling = 7

    // MARK: the checks

    /// What is wrong with `rows` for the actions `keys`: a key with no row, a command the catalog lacks.
    static func gaps(_ keys: [String], _ rows: [String: Parity], catalog: Set<String> = catalogIDs) -> [String] {
        Set(keys).sorted().compactMap { key in
            switch rows[key] {
            case nil: "\(key) has no parity row"
            case .command(let id) where !catalog.contains(id): "\(key) names \(id), which isn't in Design's catalog"
            case .pending(let issue) where issue <= 0: "\(key) is pending without an issue"
            case .uiOnly(let why) where why.isEmpty: "\(key) is uiOnly without a reason"
            default: nil
            }
        }
    }

    static let catalogIDs = Set(DesignWorkspace.commands.map(\.id))

    static var toolbarKeys: [String] { DesignToolbarItem.allCases.map(\.identifier) }

    /// The menu items Sources/DesignApp builds, and any `menu.item(` whose first argument this test can't read.
    static func menuKeys(_ files: [(name: String, text: String)]) throws -> (keys: [String], unread: [String]) {
        let literal = try Regex(#"(?:menu\.item\(\s*|\.spec\()"([^"]+)""#)
        let anyItem = try Regex(#"menu\.item\(\s*([^"\s][^,)]*)"#)
        let plain = try Regex(#"\b(?:Button|Toggle)\("([^"]+)""#)
        var keys: [String] = [], unread: [String] = []
        for file in files {
            keys += file.text.matches(of: literal).compactMap { $0.output[1].substring.map(String.init) }
            for match in file.text.matches(of: anyItem) {
                guard let arg = match.output[1].substring.map(String.init) else { continue }
                if arg.hasPrefix("DesignMenuState.objectID(") { continue }
                unread.append("\(file.name): menu.item(\(arg)")
            }
            if file.text.contains("CopyAsMenu(") { keys += ["edit.copy-as", "edit.paste-as-image"] }
            if file.name == "DesignCommands.swift" || file.name.hasSuffix("Menu.swift") {
                keys += file.text.matches(of: plain).compactMap { $0.output[1].substring.map(String.init) }
            }
        }
        // The Object items' ids are made from their enums' titles (`DesignMenuState.objectID`).
        keys += (DesignArrangeStep.allCases.map(\.title) + DesignAlignEdge.allCases.map(\.title)
            + DesignDistributeAxis.allCases.map(\.title)).map(DesignMenuState.objectID)
        return (keys, unread)
    }

    static func appSources() throws -> [(name: String, text: String)] {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/DesignApp")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }.sorted().map {
            ($0, try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8))
        }
    }

    // MARK: Design today

    @Test func everyToolbarItemHasARow() {
        #expect(Self.gaps(Self.toolbarKeys, Self.toolbar) == [])
    }

    @Test func everyPaletteToolIsACommand() {
        let missing = DesignTool.allCases.map { "tool." + $0.rawValue }.filter { !Self.catalogIDs.contains($0) }
        #expect(missing == [], "a palette tool has no tool.* command")
    }

    @Test func everyMenuItemHasARow() throws {
        let (keys, unread) = try Self.menuKeys(Self.appSources())
        #expect(unread == [], "a menu item's id isn't a literal or DesignMenuState.objectID; teach menuKeys to read it")
        #expect(keys.count > 40, "the scan found \(keys.count) menu items; it no longer reads Sources/DesignApp")
        #expect(Self.gaps(keys, Self.menu) == [])
    }

    @Test func gapsOnlyGoDown() {
        let gaps = (Array(Self.toolbar.values) + Array(Self.menu.values)).filter {
            if case .command = $0 { return false }
            return true
        }
        #expect(gaps.count <= Self.ceiling, "a new action has no command; add one, or mark it pending with its issue")
        #expect(gaps.count == Self.ceiling, "a row became a command: lower `ceiling` to \(gaps.count)")
    }

    // MARK: the checks catch what they are for

    @Test func aNewToolbarButtonWithNoRowFails() {
        #expect(Self.gaps(Self.toolbarKeys + ["design.bar.share"], Self.toolbar) == ["design.bar.share has no parity row"])
    }

    @Test func aNewMenuItemWithNoRowFails() throws {
        let added = [(name: "DesignShareMenu.swift", text: #"menu.item("file.share", systemImage: "square.and.arrow.up") {}"# + "\nButton(\"Print\") {}")]
        let (keys, unread) = try Self.menuKeys(Self.appSources() + added)
        #expect(unread == [])
        #expect(Self.gaps(keys, Self.menu) == ["Print has no parity row", "file.share has no parity row"])
    }

    @Test func aCommandRowTheCatalogLacksFails() {
        var rows = Self.toolbar
        rows["design.bar.save"] = .command("file.save-all")
        #expect(Self.gaps(Self.toolbarKeys, rows) == ["design.bar.save names file.save-all, which isn't in Design's catalog"])
    }

    @Test func aMenuItemWithAnUnreadableIDFails() throws {
        let (_, unread) = try Self.menuKeys([(name: "DesignX.swift", text: "menu.item(someID, systemImage: \"x\") {}")])
        #expect(unread == ["DesignX.swift: menu.item(someID"])
    }
}
