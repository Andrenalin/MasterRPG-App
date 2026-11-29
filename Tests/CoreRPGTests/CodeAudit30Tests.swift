// @copyright André Trettin

#if canImport(Testing)
import CoreData
import Foundation
import Testing

@testable import CoreRPG

// MARK: - §3 Concurrency

/// CODE_AUDIT_30 §3: bookmark and link register writes that ran during an await.
@Suite("Code audit 30 – CoreRPG concurrency")
struct CodeAudit30ConcurrencyTests {
    private func storeUrl(_ name: String) -> URL {
        (FileManager.groupURL ?? URL.documentsDirectory).appending(path: "\(name).json")
    }

    @Test("A bookmark change made while a write is in flight is written too (§3.1)")
    func bookmarkChangeDuringWriteIsKept() async {
        let name = "BookmarkAudit30\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(at: storeUrl(name)) }
        let sut = FileBookmarkModel(name: name, priority: .userInitiated)
        _ = await sut.bookmarkData(for: UUID(), folder: false)
        let ids = (0..<60).map { _ in UUID() }

        // Changes spread over the time of several writes, so some arrive while one is suspended
        // after it merged the change sets.
        await withTaskGroup(of: Void.self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask {
                    try? await Task.sleep(for: .microseconds(index * 500))
                    await sut.changeBookmarks(fileId: id, data: Data(id.uuidString.utf8), folder: false)
                }
            }
        }

        for id in ids {
            #expect(await sut.bookmarkData(for: id, folder: false) == Data(id.uuidString.utf8), "kept in memory")
        }
        let reader = FileBookmarkModel(name: name, priority: .userInitiated)
        for id in ids {
            #expect(await reader.bookmarkData(for: id, folder: false) == Data(id.uuidString.utf8), "written to disk")
        }
    }

    @Test("A bookmark removal that was requested before a save never removes the newer bookmark (§3.6)")
    func earlierRemovalDoesNotRemoveLaterSave() async {
        let name = "BookmarkOrder30\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(at: storeUrl(name)) }
        let sut = FileBookmarkModel(name: name, priority: .userInitiated)
        let id = UUID()
        let removal = sut.nextSequence()
        let save = sut.nextSequence()

        // The save was asked for later but reaches the actor first.
        await sut.changeBookmarks(fileId: id, data: Data("new".utf8), folder: false, sequence: save)
        await sut.removeBookmark(fileId: id, sequence: removal)

        #expect(await sut.bookmarkData(for: id, folder: false) == Data("new".utf8))
    }

    @Test("A link removed while the register is still loading does not come back (§3.5)")
    @MainActor
    func deregisterDuringHydrationIsKept() async throws {
        let controller = CoreDataPersistenceController(inMemory: true, currentActor: .mainApp)
        controller.loadDatabase(bundles: [CoreRPG.Resources.bundle])
        defer { controller.model.stop() }
        let container = try #require(controller.model.container)
        let context = container.newBackgroundContext()
        try #require(container.managedObjectModel.entitiesByName["LinkReferenceDataModel"] != nil)
        let source = ItemRowModel(itemId: UUID(), entryId: UUID(), typeId: .adventure)
        let destination = ItemRowModel(itemId: UUID(), typeId: .map)
        let link = LinkRegisterModel(name: "Map", source: source, destination: destination, linkNumber: 0)
        try await context.perform {
            let row = NSEntityDescription.insertNewObject(forEntityName: "LinkReferenceDataModel", into: context)
            row.setValue(link.id, forKey: "uuid")
            row.setValue("Map", forKey: "name")
            row.setValue(source.itemId, forKey: "sourceId")
            row.setValue(source.entryId, forKey: "sourceEntryId")
            row.setValue(Int16(NetworkModules.adventure.rawValue), forKey: "sourceModule")
            row.setValue(destination.itemId, forKey: "destinationId")
            row.setValue(Int16(NetworkModules.map.rawValue), forKey: "destinationModule")
            row.setValue(Int64(0), forKey: "linkNumber")
            try context.save()
        }
        let sut = LinkRegisterController(root: nil)

        // The removal runs before the hydration task lands its batch.
        let hydration = sut.setup(context: context)
        sut.deregister(links: [link])
        await hydration?.value

        #expect(sut.model.items[destination.itemId]?.isEmpty ?? true, "the stored row is not appended again")
        #expect(sut.model.pendingAffectedSourceIds.contains(source.itemId), "the stale row is deleted on the next save")
    }
}

// MARK: - §5 Bugs

@Suite("Code audit 30 – level search")
struct CodeAudit30LevelSearchTests {
    @Test("A spoken level range leaves no range end behind as required text (§5.6)",
          arguments: ["level 3-5 adventures", "level 3 to 5 adventures", "Stufe 3 bis 5 Abenteuer", "levels 3 – 5 adventures"])
    func rangeIsParsed(text: String) throws {
        let query = try #require(LevelSearchQuery(parsing: text))
        #expect(query.filter.level == 3)
        #expect(query.filter.upperLevel == 5)
        #expect(query.filter.kind == .adventure)
        #expect(query.text.isEmpty, "left over: \(query.text)")
    }

    @Test("A party size is no search text (§5.6)",
          arguments: ["level 4 adventures for 4 players", "Abenteuer für 5 Spieler der Stufe 4", "level 4 adventure for 3 to 5 characters"])
    func partySizeIsDropped(text: String) throws {
        let query = try #require(LevelSearchQuery(parsing: text))
        #expect(query.filter.level == 4)
        #expect(query.text.isEmpty, "left over: \(query.text)")
    }

    @Test("A level word followed by its number wins over a number word before it (§5.6)")
    func levelWordAndNumberWins() throws {
        let query = try #require(LevelSearchQuery(parsing: "one level 5 adventure"))
        #expect(query.filter.level == 5)
        #expect(query.text.isEmpty, "left over: \(query.text)")
    }

    @Test("A level range adventure is found for every level in its range and around a searched range (§5.6)")
    func rangeFilterOverlaps() {
        let filter = LevelSearchFilter(level: 3, upperLevel: 5, kind: .adventure)
        #expect(filter.matchesAdventure(levels: 5...8))
        #expect(filter.matchesAdventure(levels: 1...3))
        #expect(!filter.matchesAdventure(levels: 6...8))
        #expect(filter.monsterDistance(rating: 6) != nil, "within the tolerance of the upper end")
        #expect(filter.monsterDistance(rating: 4) == 0)
    }

    @Test("The levels of a level phrase are no character count (§5.6)")
    func levelRangeIsNoCharacterCount() {
        let facts = AdventurePartyFacts(text: "An adventure for level 1-4 PCs.")
        #expect(facts.levels == 1...4)
        #expect(facts.characters == nil)
    }

    @Test("The highest level band can be read back (§5.6)")
    func topBandIsReadable() throws {
        let band = try #require(AdventurePartyFacts(levels: 29...30).levelBand)
        #expect(band == "29-30")
        #expect(AdventurePartyFacts.levels(inTag: band) == 29...30)
    }
}

@Suite("Code audit 30 – links")
struct CodeAudit30LinkTests {
    private let address = "RPG://TABLES/0/558DA4B8-1234-5678-9ABC-54110398CBF3"

    private func expanded(_ link: String, with text: String) -> String {
        link + LinkExpandHighLightValues.begin.rawValue + text + LinkExpandHighLightValues.end.rawValue
    }

    @Test("A link whose label differs from the target's name still expands and collapses (§5.7)")
    func labelDifferentFromNameToggles() {
        let link = "[wolf](\(address))"
        let text = "A \(link) howls."
        let rebuilt = "[Wolf](\(address))"

        let opened = text.toggleLink(url: rebuilt, with: "Details")
        #expect(opened == "A \(expanded(link, with: "Details")) howls.")

        let closed = opened.toggleLink(url: rebuilt, with: "Details")
        #expect(closed == text)
    }

    @Test("Removing a link whose label differs from the name replaces the whole link (§5.7)")
    func labelDifferentFromNameRemoves() {
        let link = "[Das \\[alte\\] Rudel](\(address))"
        let opened = "A \(expanded(link, with: "Details")) howls."

        let removed = opened.toggleLink(url: "[Wolf](\(address))", with: "Wolf", remove: true)
        #expect(removed == "A Wolf howls.")
    }

    @Test("A link with a lowercase id gets its own range, not the whole text (§5.15)")
    @MainActor
    func lowercaseIdLinkHasItsOwnRange() throws {
        let link = "[Wolf](RPG://TABLES/0/558da4b8-1234-5678-9abc-54110398cbf3)"
        let text = "Before \(link) after."

        let found = try #require(LinkReplaceController.links(for: text).first)

        #expect(found.range == text.range(of: link))
    }
}

@Suite("Code audit 30 – Foundry assets and downloads")
struct CodeAudit30ResourceTests {
    private let small = FoundryImportLimits(maximumArchiveSize: 100, maximumResourceBatchSize: 10)

    private func resolve(_ sizes: [String: Int], limits: FoundryImportLimits) throws -> [FoundryPackageResource] {
        try FoundryPackageResourceResolver.resolve(
            assetPaths: sizes.keys.sorted(),
            packageDirectory: nil,
            packageId: "world",
            basePath: "",
            contains: { sizes[$0] != nil },
            data: { sizes[$0].map { Data(count: $0) } },
            limits: limits
        )
    }

    @Test("Preflight accepts assets that only add up to more than the batch limit (§5.10)")
    func assetsAddingUpPassPreflight() throws {
        let resources = try resolve(["art/a.webp": 6, "art/b.webp": 6, "art/c.webp": 6], limits: small)
        #expect(resources.allSatisfy { $0.location == .packaged })
    }

    @Test("Preflight still refuses one asset over the limit, and assets over the archive limit (§5.10)")
    func oversizedAssetsAreRefused() {
        #expect(throws: FoundryImportError.self) { try resolve(["art/huge.webp": 11], limits: small) }
        let many = Dictionary(uniqueKeysWithValues: (0..<11).map { ("art/\($0).webp", 10) })
        #expect(throws: FoundryImportError.self) { try resolve(many, limits: small) }
    }

    @Test("A download reached through NAT64 is judged by its embedded IPv4 address (§5.11)")
    func nat64AddressIsJudgedByItsIPv4Address() {
        // 64:ff9b::5db8:d822 is 93.184.216.34, a public host.
        #expect(URL.isPublicAddressLiteral("64:ff9b::5db8:d822"))
        #expect(URL.isPublicAddressLiteral("[64:ff9b::5db8:d822]"))
        // 64:ff9b::a00:1 is 10.0.0.1, 64:ff9b::7f00:1 is 127.0.0.1.
        #expect(!URL.isPublicAddressLiteral("64:ff9b::a00:1"))
        #expect(!URL.isPublicAddressLiteral("64:ff9b::7f00:1"))
    }
}

@Suite("Code audit 30 – editors")
@MainActor
struct CodeAudit30EditorTests {
    @Test("Where the plain text is edited directly (tvOS), a reset keeps the typed text (§5.12)")
    func plainTextSourceKeepsTypedText() {
        let model = TextEditModel(linkRegisterController: nil)
        model.attributedText = AttributedString("Old text")
        model.isPlainTextSource = true
        model.text = "Typed on the TV"

        model.resetText()

        #expect(model.text == "Typed on the TV")
    }

    @Test("Where the attributed text is edited, a reset still rebuilds the plain text (§5.12)")
    func attributedSourceStillResets() {
        let model = TextEditModel(linkRegisterController: nil)
        model.isPlainTextSource = false
        model.text = "Stale"
        model.attributedText = AttributedString("Edited")

        model.resetText()

        #expect(model.text == "Edited")
    }
}

@Suite("Code audit 30 – persistent history")
struct CodeAudit30HistoryTests {
    @Test("A history pass that finds nothing to merge moves the actor's position up to the pass (§5.22)")
    func emptyPassAdvancesThePosition() {
        let now = Date.now
        let monthAgo = now.addingTimeInterval(-30 * 86_400)

        #expect(PersistentHistoryTimestamps.positionAfterEmptyPass(current: monthAgo, passStart: now) == now,
                "else the cleanup never passes the first launch")
        #expect(PersistentHistoryTimestamps.positionAfterEmptyPass(current: nil, passStart: now) == now)
        #expect(PersistentHistoryTimestamps.positionAfterEmptyPass(current: now.addingTimeInterval(60), passStart: now) == nil,
                "a position is never rewound")
    }
}

@Suite("Code audit 30 – Foundry manifests")
struct CodeAudit30FoundryManifestTests {
    @Test("Only a file named exactly like a manifest is a manifest (§5.38)")
    func manifestNameMustMatchExactly() {
        #expect(FoundryVTTDecoder.manifestKind(forPath: "worlds/crypt/world.json") == .world)
        #expect(FoundryVTTDecoder.manifestKind(forPath: "System.JSON") == .system)
        #expect(FoundryVTTDecoder.manifestKind(forPath: "data/underworld.json") == nil)
        #expect(FoundryVTTDecoder.manifestKind(forPath: "mymodule.json") == nil)
    }
}

@Suite("Code audit 30 – cloud folder scan")
struct CodeAudit30CloudScanTests {
    @Test("A dataless iCloud file without an .icloud stub is a placeholder, so it is not hashed (§5.39)")
    func datalessFileIsAPlaceholder() {
        #expect(CloudFolderScan.isPlaceholder(fileName: "Map.png", realName: "Map.png", isUbiquitous: true, status: .notDownloaded))
        #expect(CloudFolderScan.isPlaceholder(fileName: ".Map.png.icloud", realName: "Map.png", isUbiquitous: true, status: nil))
        #expect(!CloudFolderScan.isPlaceholder(fileName: "Map.png", realName: "Map.png", isUbiquitous: true, status: .current))
        #expect(!CloudFolderScan.isPlaceholder(fileName: "Map.png", realName: "Map.png", isUbiquitous: true, status: .downloaded))
        #expect(!CloudFolderScan.isPlaceholder(fileName: "Map.png", realName: "Map.png", isUbiquitous: false, status: nil), "a local file")
    }
}

@Suite("Code audit 30 – import review")
@MainActor
struct CodeAudit30ImportReviewTests {
    @Test("Choosing the imported version keeps the imported entry order (§5.37)")
    func importedDecisionKeepsImportedOrder() throws {
        let itemId = UUID()
        let first = FakeEntryModel(id: UUID(), name: "First", content: "1")
        let second = FakeEntryModel(id: UUID(), name: "Second", content: "2")
        let existing = FakeItemModel(id: itemId, name: "Item", entries: [first, second])
        let imported = FakeItemModel(id: itemId, name: "Item", entries: [second, first])
        let itemModel = SingleItemImportModel.from(
            item: SingleReviewItem(existing: existing, imported: imported, merged: existing)
        )

        itemModel.applyItemDecision(.imported)

        let materialized = try #require(itemModel.materializedItem() as? FakeItemModel)
        #expect(materialized.entries.map(\.id) == [second.id, first.id])
        let preview = try #require(itemModel.materializedItem(for: .imported) as? FakeItemModel)
        #expect(preview.entries.map(\.id) == [second.id, first.id])
    }
}

@Suite("Code audit 30 – Spotlight keywords")
struct CodeAudit30SpotlightTests {
    @Test("Stored tags become Spotlight keywords, in the CRDT and the legacy format (§5.18)")
    func storedTagsBecomeKeywords() {
        #expect(StoredTags.keywords(CRDT(wrappedValue: ["Fire", "Ice"]).rawValue) == ["Fire", "Ice"])
        #expect(StoredTags.keywords("Fire, Ice") == ["Fire", "Ice"])
        #expect(StoredTags.keywords(nil) == nil)
        #expect(StoredTags.keywords("") == nil)
        #expect(StoredTags.keywords(CRDT(wrappedValue: [String]()).rawValue) == nil)
    }
}

@Suite("Code audit 30 – adventure levels")
struct CodeAudit30AdventureLevelTests {
    @Test("An adventure is found by its band tag or by the range its text names (§5.14)")
    func tagBandOrTextRangeMatches() {
        let ranges = AdventurePartyFacts.adventureLevelRanges(
            tags: ["1-4"],
            name: "Crypt",
            description: "An adventure for levels 3-5."
        )
        #expect(ranges.contains(1...4))
        #expect(ranges.contains(3...5))
        #expect(LevelSearchFilter(level: 5, kind: .adventure).matchesAdventure(anyOf: ranges), "level 5 is in the text's range")
        #expect(LevelSearchFilter(level: 1, kind: .adventure).matchesAdventure(anyOf: ranges), "level 1 is in the tag's band")
        #expect(!LevelSearchFilter(level: 6, kind: .adventure).matchesAdventure(anyOf: ranges))
    }

    @Test("Without a level tag the text alone decides (§5.14)")
    func textAloneDecides() {
        let ranges = AdventurePartyFacts.adventureLevelRanges(tags: ["Ghosts"], name: "", description: "For level 7 characters.")
        #expect(ranges == [7...7])
    }
}

// MARK: - §6 Security

@Suite("Code audit 30 – Foundry security")
struct CodeAudit30FoundrySecurityTests {
    @Test("Loose JSON files without a manifest get the collection cap of declared packs (§6.3)")
    func looseJSONDiscoveryIsBounded() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "Audit30LooseJSON-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // The file listing is bounded by the document limit (100 000 by default); the number of
        // collections has its own, lower cap that every other discovery path checks.
        // One past `FoundryVTTDecoder.maximumCollectionSpecs` (file-private, 1 000).
        let count = 1_001
        for index in 0 ..< count {
            try Data("[]".utf8).write(to: directory.appending(path: "pack-\(index).foundry.json"))
        }
        let reader = FoundryVTTImportReader()

        await #expect(throws: FoundryImportError.tooManyDocuments(count)) {
            _ = try await reader.read(from: directory)
        }
    }
}

// MARK: - §7 Performance

#if !os(tvOS)
@MainActor
@Suite("Code audit 30 – CoreRPG performance")
struct CodeAudit30PerformanceTests {
    @Test("An unchanged widget snapshot is not written again and does not reload the widgets (§7.7)")
    func unchangedWidgetSnapshotIsSkipped() throws {
        let defaults = try #require(UserDefaults(suiteName: "Audit30Widget\(UUID().uuidString)"))
        let model = ItemDataModel()
        let id = UUID()
        model.itemData[id] = FakeItemModel(id: id, name: "Hero", category: .entry)
        model.items = [id]
        var reloads = 0

        ContentWidgetSnapshot.publish(module: .value, from: model, defaults: defaults) { _ in reloads += 1 }
        ContentWidgetSnapshot.publish(module: .value, from: model, defaults: defaults) { _ in reloads += 1 }
        #expect(reloads == 1, "every save publishes; an unchanged snapshot is no news to the widget")

        model.itemData[id] = FakeItemModel(id: id, name: "Heroine", category: .entry)
        ContentWidgetSnapshot.publish(module: .value, from: model, defaults: defaults) { _ in reloads += 1 }
        #expect(reloads == 2, "a renamed character reaches the widget")
    }
}
#endif

@MainActor
@Suite("Code audit 30 – import review rebuilds")
struct CodeAudit30ImportReviewRebuildTests {
    private func reviewItem() -> (ImportReviewItemModel, SingleItemImportModel) {
        let itemId = UUID()
        let itemModel = SingleItemImportModel.from(item: SingleReviewItem(
            existing: FakeItemModel(id: itemId, name: "Existing"),
            imported: FakeItemModel(id: itemId, name: "Imported"),
            merged: FakeItemModel(id: itemId, name: "Merged")
        ))
        return (ImportReviewItemModel(id: itemId, kind: .different, itemModel: itemModel), itemModel)
    }

    @Test("A sheet preview is not rebuilt for a decision on an item it does not show (§7.5)")
    func previewIgnoresItemsItDoesNotShow() {
        let (shown, shownModel) = reviewItem()
        let (other, otherModel) = reviewItem()
        let reviewModel = ImportReviewModel(modules: [ImportReviewModule(id: .adventure, reviewItems: [shown, other])])
        let before = reviewModel.sheetRebuildSignature(forItemIds: [shown.id])

        otherModel.applyItemDecision(.existing)
        #expect(reviewModel.sheetRebuildSignature(forItemIds: [shown.id]) == before, "another item's choice")

        shownModel.applyItemDecision(.existing)
        #expect(reviewModel.sheetRebuildSignature(forItemIds: [shown.id]) != before, "the shown item's choice")
    }

    @Test("A sheet preview is rebuilt for a decision on a linked item it shows (§7.5)")
    func previewFollowsLinkedItems() {
        let (shown, _) = reviewItem()
        let (linked, linkedModel) = reviewItem()
        let reviewModel = ImportReviewModel(modules: [ImportReviewModule(id: .adventure, reviewItems: [shown, linked])])
        let before = reviewModel.sheetRebuildSignature(forItemIds: [shown.id, linked.id])

        linkedModel.applyItemDecision(.existing)
        #expect(reviewModel.sheetRebuildSignature(forItemIds: [shown.id, linked.id]) != before)
    }

    @Test("The items a sheet preview shows are its own and every linked one, at any depth (§7.5)")
    func shownItemIdsWalkTheTree() {
        let ownId = UUID()
        let linkedId = UUID()
        let deepId = UUID()
        let deep = SheetModel(source: ItemRowModel(itemId: deepId, typeId: .photo), name: "", description: "", entries: [])
        let linked = SheetModel(source: ItemRowModel(itemId: linkedId, typeId: .photo), name: "", description: "", entries: [deep])
        let sheet = SheetModel(source: ItemRowModel(itemId: ownId, typeId: .adventure), name: "", description: "", entries: [linked])

        #expect(ImportReviewModel.shownItemIds(of: sheet, including: ownId) == [ownId, linkedId, deepId])
        #expect(ImportReviewModel.shownItemIds(of: nil, including: ownId) == [ownId])
    }
}

// MARK: - §8 SwiftUI / UI

@MainActor
@Suite("Code audit 30 – CoreRPG UI")
struct CodeAudit30UITests {
    @Test("The iCloud status and the repair phases are translated (§8.4)")
    func statusAndPhaseTitlesAreTranslated() throws {
        let german = try #require(Bundle.module.path(forResource: "de", ofType: "lproj").flatMap(Bundle.init(path:)))
        let statuses: [CloudKitAccountStatus] = [.notChecked, .noAccount, .available, .restricted, .temporarilyUnavailable, .unavailable]
        let phases: [ValidatePhase] = [.repairFolders, .validateLinks, .saveChanges]

        for title in statuses.map(\.title) + phases.map(\.title) {
            #expect(german.localizedString(forKey: title, value: nil, table: nil) != title, "\(title)")
        }
    }

    @Test("The quick editor button names the entry it edits, not the sheet (§8.5)")
    func quickEditorNamesTheEntry() {
        let title = SheetEntryQuickEditButton.title(entry: SheetButtonPreviewData.entry, parent: SheetButtonPreviewData.parent)

        #expect(title.contains("Background"))
        #expect(!title.contains("Character"))
    }
}

#endif
