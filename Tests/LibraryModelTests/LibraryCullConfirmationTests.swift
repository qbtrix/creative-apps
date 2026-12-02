// LibraryCullConfirmationTests.swift: the loupe's short confirmation after a
// cull key (#3634). A cull in the loupe leaves `cullConfirmation` saying what
// changed and on which photo, with a serial that moves on every cull so the
// same key twice shows twice; a grid cull, a refused cull, a step or leaving
// the loupe leaves none. The loupe's title is its readout without the cull
// summary, which the loupe draws as icons; the capsule names the culled photo
// once Auto Advance shows another. Runs on Linux and macOS.
import LibraryModel
import Testing

@Test func aLoupeCullSaysWhatChangedOnWhichPhoto() throws {
    var catalog = LibraryCatalog()
    catalog.loadSamples()
    let order = catalog.sortedItems
    try #require(order.count >= 2)
    catalog.open(order[0].id)
    #expect(catalog.cullConfirmation == nil)
    catalog.cull(.rating(3))
    let first = try #require(catalog.cullConfirmation)
    #expect(first.change == .rating(3))
    #expect(first.text == "3 stars")
    #expect(first.photoName == order[0].name, "Auto Advance moved on, but the confirmation names the rated photo")
    catalog.cull(.rating(3))
    let second = try #require(catalog.cullConfirmation)
    #expect(second.serial != first.serial, "the same key twice must show twice")
}

@Test func confirmationWordsForEveryChange() {
    let words: [(CullChange, String)] = [
        (.rating(0), "No stars"), (.rating(1), "1 star"), (.rating(5), "5 stars"),
        (.flag(.pick), "Picked"), (.flag(.reject), "Rejected"), (.flag(.none), "Flag cleared"),
        (.label(.red), "Red label"), (.label(nil), "Label cleared"),
    ]
    for (change, text) in words {
        #expect(CullConfirmation(change: change, photoName: "A", serial: 1).text == text)
    }
}

@Test func noConfirmationInTheGridOrAfterLeavingTheLoupe() throws {
    var catalog = LibraryCatalog()
    catalog.loadSamples()
    catalog.setAutoAdvance(false)
    let order = catalog.sortedItems
    try #require(order.count >= 2)
    catalog.select([order[0].id])
    catalog.cull(.flag(.pick))
    #expect(catalog.cullConfirmation == nil, "a grid cull shows on the cell's badges")
    catalog.open(order[0].id)
    catalog.cull(.flag(.reject))
    #expect(catalog.cullConfirmation?.text == "Rejected")
    catalog.stepLoupe(by: 1)
    #expect(catalog.cullConfirmation == nil, "a step leaves the old photo's confirmation behind")
    catalog.cull(.label(.red))
    #expect(catalog.cullConfirmation != nil)
    catalog.showGrid()
    #expect(catalog.cullConfirmation == nil, "coming back to the loupe must not replay it")
}

@Test func theLoupeTitleIsTheReadoutWithoutTheCullSummary() throws {
    var catalog = LibraryCatalog()
    catalog.loadSamples()
    let first = try #require(catalog.sortedItems.first)
    #expect(catalog.loupeTitle == nil)
    catalog.open(first.id)
    let title = try #require(catalog.loupeTitle)
    let readout = try #require(catalog.loupeReadout)
    #expect(readout.hasPrefix(title + "  ·  "))
    #expect(title == "\(first.name)  ·  \(catalog.loupePosition ?? "")")
}

@Test func theConfirmationNamesThePhotoOnlyOnceTheLoupeMovedOn() throws {
    var catalog = LibraryCatalog()
    catalog.loadSamples()
    let order = catalog.sortedItems
    try #require(order.count >= 2)
    catalog.open(order[0].id)
    catalog.cull(.label(.red))
    #expect(catalog.cullConfirmationText == "Red label", "a label never advances")
    catalog.cull(.flag(.pick))
    #expect(catalog.cullConfirmationText == "Picked  ·  \(order[0].name)")
}
