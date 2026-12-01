// PhotoJourneyTests+FileFlow.swift: PFJ1 (packet docs/blueprints/photo/features/file-flow.md, Journey
// steps; PF-6 written, PF-7 turned on live). Photo opens Sunset.png on the suite's `weekOfWork` recents:
// File > Open Recent ▸ lists Photo's files from the suite's one list (File is opened again, up to three times,
// while the open's note lands); Logo.png dropped on the canvas shows
// "Place in Sunset" and lands as a layer "Logo" that one Undo removes; Intro.halo dropped opens in Halo;
// File > Open In ▸ Library hands the image to Library. The files are dragged from a small window the test
// runner shows (Journey+FileDrag.swift), each held a second over the canvas before the release, as Flare's
// and Photo's drop-fit journeys do (without it a drop was sometimes refused, operation 0). The marks are read after the drag returns, about 4 s after the drop,
// so Photo launches with `-SuiteDropLinger 15` to keep each mark up past its 3 s. Library is found by its running
// bundle's URL, since Launch Services may not know its id yet when Open In has just started it.
import AppKit
import XCTest

final class PhotoFileFlowJourneyTests: XCTestCase {
    /// The drop mark's identifier (SuiteFileControlID.dropMark).
    private static let dropMark = "suite.file.drop-mark"

    @MainActor func testDropImageAsLayer() throws {
        // Step 1: launch Photo on the week's recents with Sunset.png open.
        let folder = FileManager.default.temporaryDirectory.appending(path: "photo-file-flow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let sunset = folder.appending(path: "Sunset.png")
        try writeTestPhoto(to: sunset)
        let photo = Journey("Photo", self, arguments: photoArguments(open: sunset) + ["-SuiteFixture", "weekOfWork"]
                            // XCUI's drag returns about 4 s after the drop; the mark's 3 s would be gone.
                            + ["-SuiteDropLinger", "15"])
        XCTAssert(photo.window(named: "Sunset.png").waitForExistence(timeout: 30), "Sunset.png didn't open")

        // File has one Open Recent ▸ (the suite's), listing Photo's files.
        let file = photo.app.menuBars.firstMatch.menuBarItems["File"]
        let recent = file.menuItems["Open Recent"]
        // The open notes Sunset.png in the shared list off the main actor, and a menu already open doesn't take
        // the update, so a list that isn't there yet gets the menu opened again, as a person would.
        var listed = false
        for attempt in 0..<3 where !listed {
            if attempt > 0 { photo.press(.escape); photo.press(.escape); sleep(1) }
            file.click()
            XCTAssert(recent.waitForExistence(timeout: 5), "File has no Open Recent")
            recent.hover()
            listed = file.menuItems["Sunset.png"].waitForExistence(timeout: 3)
        }
        XCTAssertEqual(file.menuItems.matching(NSPredicate(format: "title == %@", "Open Recent")).count, 1,
                       "File shows more than one Open Recent")
        XCTAssert(listed, "Open Recent doesn't list Sunset.png after three openings of File")
        photo.shot("open-recent", screen: true)
        photo.press(.escape)
        photo.press(.escape)

        // Step 2: Logo.png dropped on the canvas: the mark says it places, a layer "Logo" lands in one
        // Place step, and one Undo takes it away.
        let canvas = photo.element("suite.canvas")
        XCTAssert(canvas.waitForExistence(timeout: 5), "Photo shows no canvas (suite.canvas)")
        let mark = photo.app.descendants(matching: .any)[Self.dropMark]
        let logo = photo.app.staticTexts["Logo"]
        XCTAssertFalse(logo.exists, "Sunset.png already has a layer Logo")
        let logoFile = folder.appending(path: "Logo.png")
        try writeTestPhoto(to: logoFile, width: 200, height: 150)
        dragFile(logoFile, onto: canvas, hold: 1)
        XCTAssert(mark.waitForExistence(timeout: 5), "dropping Logo.png showed no mark")
        XCTAssert(mark.label.hasPrefix("Place in Sunset"), "the mark reads \(mark.label), not Place in Sunset")
        XCTAssert(logo.waitForExistence(timeout: 10), "dropping Logo.png listed no layer Logo")
        let undo = photo.app.buttons["Undo Place"]
        XCTAssert(undo.waitForExistence(timeout: 5), "the drop made no Place step")
        photo.shot("drop-placed")
        undo.click()
        XCTAssert(logo.waitForNonExistence(timeout: 5), "one Undo didn't take the layer Logo away")
        photo.shot("drop-undone")

        // Step 3: Intro.halo dropped on the canvas: the mark says Halo, and Halo opens it.
        let intro = folder.appending(path: "Intro.halo")
        FileManager.default.createFile(atPath: intro.path, contents: Data())
        dragFile(intro, onto: canvas, hold: 1)
        let toHalo = NSPredicate(format: "label == %@", "Open in Halo")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: toHalo, evaluatedWith: mark)], timeout: 5), .completed,
                       "dropping Intro.halo didn't say it opens in Halo")
        // Not audited: Halo is already launching, and its window can cover Photo's on screen, so the audit would
        // read Halo's pixels at Photo's controls (contrast 1.00:1 on blank text). drop-placed and drop-undone
        // audit this same window.
        photo.shot("drop-hand-off", element: photo.app.windows.firstMatch, audit: false)
        let halo = XCUIApplication(bundleIdentifier: "org.creativesuite.halo")
        XCTAssert(halo.wait(for: .runningForeground, timeout: 30), "Halo didn't open Intro.halo")
        halo.terminate()
        photo.app.activate()

        // Step 4: File > Open In ▸ Library: Library imports Sunset.png.
        file.click()
        let openIn = file.menuItems["Open In"]
        XCTAssert(openIn.waitForExistence(timeout: 5), "File has no Open In")
        XCTAssert(openIn.isEnabled, "Open In is off with Sunset.png open and saved")
        openIn.hover()
        let library = file.menuItems["Library"]
        XCTAssert(library.waitForExistence(timeout: 5), "Open In doesn't offer Library")
        library.click()
        let libraryApp = try XCTUnwrap(Self.started("org.creativesuite.library"), "Open In ▸ Library didn't start Library")
        XCTAssert(libraryApp.wait(for: .runningForeground, timeout: 30), "Open In ▸ Library didn't open Library")
        libraryApp.terminate()
    }

    /// The app with `bundleID` once it runs, by its bundle's URL, or nil after 30 s. `XCUIApplication(bundleIdentifier:)`
    /// raises while Launch Services hasn't registered an app just started by path (AfterGlowJourneyTests+Switch.swift).
    @MainActor private static func started(_ bundleID: String) -> XCUIApplication? {
        let deadline = Date(timeIntervalSinceNow: 30)
        repeat {
            let process = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first { !$0.isTerminated && $0.bundleURL != nil }
            if let url = process?.bundleURL { return XCUIApplication(url: url) }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        } while Date() < deadline
        return nil
    }
}
