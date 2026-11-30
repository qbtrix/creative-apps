// LibraryCatalog.swift: the state behind Library's window: photos, collections
// with counts, the grid's sort, cell size and selection, and the browse mode.
// Linux-safe; LibraryApp changes it only through the Model's methods. Invariants:
// counts follow `items`; ids in `items` are unique; the selection holds only ids
// the collection shows, and the loupe only a photo it shows. The selection is
// SuiteKernel's `Selection<String>` (LibrarySelectionAdapter.swift), the export
// sheet's run its `ExportRun<ExportOptions>` (LibraryExportAdapter.swift).
import CoreRender
import SuiteKernel

/// A sidebar collection: a fixed source of photos.
public struct LibraryCollection: Identifiable, Sendable, Hashable {
    public let id: String
    public let name: String
    public var count: Int
}

/// Where an import is: idle, or running with its progress.
public enum ImportState: Hashable, Sendable {
    case idle
    case running(ImportProgress)
}

/// The loupe's zoom: fit to the window, 100%, or a scale (1 is 100%).
public enum LoupeZoom: Hashable, Sendable {
    case fit, actual
    case scale(Double)
}

/// A thumbnail asked of the services; `token` lets a stale answer be dropped.
public struct ThumbnailRequest: Hashable, Sendable {
    public var id: String
    public var longSide: Int
    public var token: Int
    public init(id: String, longSide: Int, token: Int) {
        self.id = id; self.longSide = longSide; self.token = token
    }
}

/// Stored state is `public internal(set)` (blueprint decision D6): the
/// Model's extension files write it; LibraryApp, another module, only reads it.
public struct LibraryCatalog: Sendable, Equatable {
    /// How many of the newest photos Recently Added shows.
    public static let recentLimit = 20
    /// The thumbnail cell's width step, in points; it stays in 80...320.
    public static let cellSizeStep = 40

    /// The sidebar's built-in rows; your collections follow them.
    static let builtInCollections = [
        LibraryCollection(id: "all", name: "All Photos", count: 0),
        // Id "favorites" predates the name; picks are called Picks everywhere a person reads (#3639).
        LibraryCollection(id: "favorites", name: "Picks", count: 0),
        LibraryCollection(id: "recent", name: "Recently Added", count: 0),
    ]

    public internal(set) var collections = builtInCollections
    public internal(set) var selectedCollectionID = "all"
    public internal(set) var items: [PhotoItem] = []
    public internal(set) var sort = LibrarySort.captureDate
    public internal(set) var cellSize = 160
    /// The grid's picks: the kernel's ordered selection with its anchor (LibrarySelectionAdapter).
    public internal(set) var picks = Selection<String>() { didSet { pickedIDs = picks.set } }
    private var pickedIDs: Set<String> = []  // the picks as a set, for O(1) lookups
    /// The selected photos. Setting it picks the ids in display order (any not shown after, sorted)
    /// and never ends the edit run; `select(_:)` is the setter that drops ids not shown.
    public internal(set) var selection: Set<String> {
        get { pickedIDs }
        set { picks.replace(order.filter(newValue.contains) + newValue.subtracting(order).sorted()) }
    }
    /// Leaving the loupe or moving its photo drops the last cull's confirmation.
    public internal(set) var mode = LibraryMode.grid { didSet { cullConfirmation = nil } }
    public internal(set) var focusedItemID: String? { didSet { cullConfirmation = nil } }  // the loupe's photo

    public internal(set) var services: LibraryServices  // left out of ==
    public internal(set) var history = CatalogHistory()
    public internal(set) var order: [String] = []  // the shown ids in sort order (LibraryOrder.swift)
    public internal(set) var importState = ImportState.idle
    public internal(set) var importNotice: ImportNotice?
    /// The copy choice of the import `file.import-folder` began (catalog-files LC-5), which the window hands
    /// to `services.importer.copying(_:)`; `copyTo` nil adds in place.
    public internal(set) var importCopy = ImportCopyOptions()
    /// The import notice whose failures are listed (CS-5); `showsImportFailures` reads it.
    public internal(set) var failuresShownFor: ImportNotice?
    /// Its own thumbnails; `thumbnails` and the rest forward to it (LibraryThumbnails.swift).
    public internal(set) var thumbnailCache = LibraryThumbnailCache()
    public internal(set) var autoAdvance = true
    public internal(set) var loupeZoom = LoupeZoom.fit
    public internal(set) var loupeRender: RenderedPhoto?
    public internal(set) var loupeRenderToken = 0
    /// The token the shown `loupeRender` landed under (the focus change's for the held thumbnail).
    public internal(set) var loupeShownToken = 0
    /// The develop program the loupe's view writes over `loupeRender` on the GPU route (suite-imaging IM-11); nil when it is plain pixels.
    public internal(set) var loupeSteps: [ToneProgram.Operation]?
    /// The token of the GPU frame whose histogram `loupeRender` shows (`showLoupeHistogram`).
    public internal(set) var loupeHistogramToken = 0
    public internal(set) var loupeError: String?
    public internal(set) var copiedSettings: DevelopSettings?
    public internal(set) var cropDraft: CropSettings?  // non-nil while cropping
    /// The loupe photo Show Original shows without its adjustments (CS-3); `showsOriginal` reads it.
    public internal(set) var originalPhotoID: String?
    /// The export sheet's run: the kernel's; `exportFinished` and `exportError` read it (LibraryExportAdapter.swift).
    public internal(set) var exportRun = ExportRun<ExportOptions>.idle
    public internal(set) var exportSummary: ExportSummary?  // the finished run's summary
    public internal(set) var catalogState = CatalogFileState.ready
    public internal(set) var saveRevision = 0
    public internal(set) var savedRevision = 0
    public internal(set) var saveError: String?
    public internal(set) var showsTestValues = false  // -LibraryTestValues
    public internal(set) var cullError: String?  // a refused cull change
    public internal(set) var cullConfirmation: CullConfirmation?  // the loupe's last cull (LibraryCulling.swift)
    public internal(set) var fileRequests: [LibraryFileRequest] = []  // file-flow work for the window
    var handedOff: [String] = []  // hand-off photos waiting for the launch read (importHandedOff)
    /// The filter bar's rules outside a smart collection (LibraryFilter.swift).
    public internal(set) var filter = LibraryFilter.all
    /// The collections you made and the smart ones, in sidebar order.
    public internal(set) var userCollections: [UserCollection] = []
    public internal(set) var collectionsRevision = 0  // bumps on every collections or filter change
    public internal(set) var collectionsSavedRevision = 0
    public internal(set) var collectionsNotice: String?  // the damaged-file notice
    public internal(set) var backup = LibraryBackupState()  // catalog-backup (LibraryBackup+Kernel.swift)
    /// Paths Delete Rejects moved to the Trash, which an import skips (cull-finish DR-6).
    public internal(set) var excludedPaths: Set<String> = []

    public init(services: LibraryServices = .fake()) {
        self.services = services
        rebuildOrder()
    }

    /// Every stored property but `services`, whose members are existentials.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        let browse = lhs.collections == rhs.collections && lhs.selectedCollectionID == rhs.selectedCollectionID
            && lhs.items == rhs.items && lhs.sort == rhs.sort && lhs.cellSize == rhs.cellSize
            && lhs.selection == rhs.selection && lhs.mode == rhs.mode && lhs.focusedItemID == rhs.focusedItemID
            && lhs.history == rhs.history && lhs.order == rhs.order
            && lhs.filter == rhs.filter && lhs.userCollections == rhs.userCollections
        let work = lhs.importState == rhs.importState && lhs.importNotice == rhs.importNotice
            && lhs.failuresShownFor == rhs.failuresShownFor
            && lhs.thumbnailCache == rhs.thumbnailCache && lhs.autoAdvance == rhs.autoAdvance
            && lhs.cullError == rhs.cullError && lhs.cullConfirmation == rhs.cullConfirmation
            && lhs.exportRun == rhs.exportRun
            && lhs.exportFinished == rhs.exportFinished && lhs.fileRequests == rhs.fileRequests
        let loupe = lhs.loupeZoom == rhs.loupeZoom && lhs.loupeRender == rhs.loupeRender
            && lhs.loupeRenderToken == rhs.loupeRenderToken && lhs.loupeShownToken == rhs.loupeShownToken
            && lhs.loupeError == rhs.loupeError && lhs.loupeSteps == rhs.loupeSteps
            && lhs.loupeHistogramToken == rhs.loupeHistogramToken
            && lhs.copiedSettings == rhs.copiedSettings && lhs.cropDraft == rhs.cropDraft && lhs.originalPhotoID == rhs.originalPhotoID
        let file = lhs.catalogState == rhs.catalogState && lhs.saveRevision == rhs.saveRevision
            && lhs.savedRevision == rhs.savedRevision && lhs.saveError == rhs.saveError
            && lhs.showsTestValues == rhs.showsTestValues
            && lhs.collectionsRevision == rhs.collectionsRevision
            && lhs.collectionsSavedRevision == rhs.collectionsSavedRevision
            && lhs.collectionsNotice == rhs.collectionsNotice && lhs.backup == rhs.backup
            && lhs.excludedPaths == rhs.excludedPaths
        return browse && work && loupe && file
    }

    public var selectedCollection: LibraryCollection? {
        collections.first { $0.id == selectedCollectionID }
    }

    /// True when the catalog holds no photos at all.
    public var isEmpty: Bool { items.isEmpty }

    /// True when the selected collection shows no photos, even if the catalog has some.
    public var isSelectedCollectionEmpty: Bool { shownItems.isEmpty }

    public var canShowLargerThumbnails: Bool { cellSize < 320 }
    public var canShowSmallerThumbnails: Bool { cellSize > 80 }

    /// Selects a collection by id and clears the selection. If the new collection
    /// hides the loupe's photo, returns to the grid (#156). An unknown id is ignored.
    public mutating func selectCollection(_ id: String) {
        guard collections.contains(where: { $0.id == id }) else { return }
        selectedCollectionID = id
        selection = []
        refreshShown()
    }

    public mutating func loadSamples(seed: UInt64 = LibrarySample.defaultSeed) {
        load(LibrarySample.items(seed: seed))
    }

    /// Replaces the photos, clears the selection and returns to the grid.
    /// A photo whose id is already taken gets the next free "<id>#2", "<id>#3", ...
    public mutating func load(_ photos: [PhotoItem]) {
        items = Self.uniquingIDs(photos)
        selection = []
        mode = .grid
        focusedItemID = nil
        recount()
        rebuildOrder()
    }

    public mutating func setSort(_ newSort: LibrarySort) {
        sort = newSort
        rebuildOrder()
    }

    /// One step larger (positive) or smaller (negative), clamped to 80...320.
    /// The step count is clamped first so a huge count cannot overflow `Int`.
    public mutating func stepCellSize(by steps: Int) {
        let span = (320 - 80) / Self.cellSizeStep
        let clampedSteps = min(max(steps, -span), span)
        cellSize = min(max(cellSize + clampedSteps * Self.cellSizeStep, 80), 320)
    }

    /// Applies `edit` to every selected photo, then keeps the counts and the
    /// selection true to the collection (unflagging in Picks drops a photo).
    mutating func editSelected(_ edit: (inout PhotoItem) -> Void) {
        guard !selection.isEmpty else { return }
        for index in items.indices where selection.contains(items[index].id) {
            edit(&items[index])
        }
        recount()
        if editCanReorder { rebuildOrder() }
        select(selection)
    }

    /// Every row and count from scratch: the built-ins, then one row per
    /// collection of yours, each counted before the bar's filter. A selected
    /// collection that is gone falls back to All Photos. Recently Added holds
    /// the newest `recentLimit`, so its count needs no sort.
    mutating func recount() {
        let favorites = items.reduce(0) { $0 + ($1.isFlagged ? 1 : 0) }
        let counts = ["all": items.count, "favorites": favorites, "recent": min(items.count, Self.recentLimit)]
        var rows = Self.builtInCollections.map { LibraryCollection(id: $0.id, name: $0.name, count: counts[$0.id] ?? 0) }
        rows += userCollections.map { LibraryCollection(id: $0.id, name: $0.name, count: photos(of: $0).count) }
        collections = rows
        if !collections.contains(where: { $0.id == selectedCollectionID }) { selectCollection("all") }
    }

    /// The counts after a metadata edit, undo or redo that replaced `before`
    /// with `after` in place: no photo was added or removed and no capture
    /// date changed, so only Picks moves, by the flags that changed.
    /// A smart collection moves by the changed photos its rules admit.
    mutating func recount(replacing before: [PhotoItem], with after: [PhotoItem]) {
        let delta = after.count(where: \.isFlagged) - before.count(where: \.isFlagged)
        if delta != 0, let index = collections.firstIndex(where: { $0.id == "favorites" }) {
            collections[index].count += delta
        }
        for user in userCollections {
            guard case .rules(let rules) = user.contents,
                let index = collections.firstIndex(where: { $0.id == user.id })
            else { continue }
            collections[index].count += after.count(where: rules.matches) - before.count(where: rules.matches)
        }
    }

    /// The photos with every id unique; the first photo with an id keeps it,
    /// and a later duplicate never takes an id another photo already owns.
    private static func uniquingIDs(_ photos: [PhotoItem]) -> [PhotoItem] {
        var taken = Set<String>()
        var keepsOwnID = [Bool]()
        keepsOwnID.reserveCapacity(photos.count)
        for photo in photos {
            keepsOwnID.append(taken.insert(photo.id).inserted)
        }
        var nextSuffix: [String: Int] = [:]
        return zip(photos, keepsOwnID).map { photo, keeps in
            if keeps { return photo }
            var id = photo.id
            var suffix = nextSuffix[photo.id] ?? 2
            while taken.contains(id) {
                id = photo.id + "#" + String(suffix)
                suffix += 1
            }
            nextSuffix[photo.id] = suffix
            taken.insert(id)
            return id == photo.id ? photo : photo.withID(id)
        }
    }

    /// The selected collection's photos through `activeFilter`, unsorted.
    var shownItems: [PhotoItem] {
        let base = collectionItems
        let filter = activeFilter
        return filter.isActive ? base.filter(filter.matches) : base
    }

    /// The selected collection's photos before the bar's filter: a set of
    /// yours its photos, a smart one every photo (its rules are the filter).
    var collectionItems: [PhotoItem] {
        switch selectedCollectionID {
        case "favorites": items.filter(\.isFlagged)
        case "recent": recentItems
        default:
            if case .photos(let ids) = selectedUserCollection?.contents {
                items.filter { ids.contains($0.id) }
            } else {
                items
            }
        }
    }

    /// The photos a collection of yours holds before the bar's filter: its
    /// set's photos, or the photos a smart one's rules admit.
    func photos(of collection: UserCollection) -> [PhotoItem] {
        switch collection.contents {
        case .photos(let ids): items.filter { ids.contains($0.id) }
        case .rules(let rules): items.filter(rules.matches)
        }
    }

    /// The newest `recentLimit` photos by capture date.
    private var recentItems: [PhotoItem] {
        Array(items.sorted { LibrarySort.captureDate.orders($1, before: $0) }.prefix(Self.recentLimit))
    }
}
