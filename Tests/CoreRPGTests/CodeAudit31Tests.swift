// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreGraphics
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import CoreRPG

// MARK: - §3 Concurrency

@MainActor
@Suite("Code audit 31: CoreRPG concurrency")
struct CodeAudit31CoreConcurrencyTests {
    /// §3.5: a removal-panel scan that finishes after the panel moved on must not publish its tree.
    @Test("A link scan for an earlier deletion does not overwrite the current panel's tree")
    func staleLinkScanIsDropped() async {
        let model = RemoveEntryListModel()
        let first = [ItemRowModel(itemId: UUID(), typeId: .adventure)]
        let second = [ItemRowModel(itemId: UUID(), typeId: .map)]
        model.present(first)
        let staleTree = [RemoveLinkTreeModel(item: first[0], link: nil, canRemove: true, counter: 1)]

        await model.updateLinkTree(for: first) {
            // The next deletion replaces the list while this scan runs.
            model.present(second)
            return staleTree
        }

        #expect(model.linkTree.isEmpty)
    }

    /// §3.5: a link removed after the register failed to load must stay removed when the retry
    /// loads the stored rows.
    @Test("A link removed after a failed hydration does not come back with the retry")
    func removalAfterFailedHydrationIsKept() async throws {
        let controller = CoreDataPersistenceController(inMemory: true, currentActor: .mainApp)
        controller.loadDatabase(bundles: [CoreRPG.Resources.bundle])
        defer { controller.model.stop() }
        let container = try #require(controller.model.container)
        let context = container.newBackgroundContext()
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
        // The state a failed fetch leaves behind: nothing loaded, no hydration running.
        sut.model.hydrationFailed = true
        sut.deregister(links: [link])
        await sut.setup(context: context)?.value

        #expect(!sut.model.hydrationFailed)
        #expect(sut.model.items[destination.itemId]?.isEmpty ?? true, "the stored row is not appended again")
    }
    /// §3.6: the session's root holds a root manager that holds the root. Without breaking that
    /// cycle every edited table outcome leaked its controllers, models and sheet.
    @Test("A discarded sheet editing session releases its root controller")
    func discardedSessionReleasesItsRoot() {
        weak var weakRoot: ItemRootController?
        do {
            let session = SimpleSheetEditingSession(module: .table, name: "Loot")
            weakRoot = session.rootController
            #expect(weakRoot != nil)
        }
        #expect(weakRoot == nil)
    }
}

// MARK: - §5 Bugs: persistence

@Suite("Code audit 31: persistence")
struct CodeAudit31PersistenceTests {
    /// §5.8: an old share-extension position no longer pins the history cleanup.
    @Test("The share extension's old position does not hold the history cleanup back")
    func extensionPositionDoesNotPinCleanup() {
        let now = Date.now
        let cleanup = PersistentHistoryTimestamps.safeCleanupTimestamp(
            positions: [
                .mainApp: now,
                .sharingExtension: now.addingTimeInterval(-30 * 86_400),
                .rpgWidget: now.addingTimeInterval(-20 * 86_400),
            ],
            now: now
        )

        #expect(cleanup == now.addingTimeInterval(-PersistentHistoryTimestamps.retention))
    }
}

// MARK: - §5 Bugs: lists

#if !os(tvOS)
@Suite("Code audit 31: lists")
struct CodeAudit31ListTests {
    /// §5.9: in selection mode the Delete key removes the checked rows, not the row opened before.
    @Test("The delete offsets in selection mode are the checked rows")
    func deleteOffsetsInSelectionMode() {
        let opened = UUID(), first = UUID(), second = UUID()
        let list = [opened, first, second]

        #expect(ModuleMenuPolicy.deleteOffsets(isSelectionMode: true, selection: [first, second], selected: opened, in: list) == IndexSet([1, 2]))
        #expect(ModuleMenuPolicy.deleteOffsets(isSelectionMode: false, selection: [first, second], selected: opened, in: list) == IndexSet([0]))
    }
}
#endif

// MARK: - §5 Lows: folder list

@MainActor
@Suite("Code audit 31: folder list")
struct CodeAudit31FolderListTests {
    private func row(itemId: UUID = UUID(), rowId: UUID = UUID()) -> FolderListItemModel {
        FolderListItemModel(id: rowId, source: ItemRowModel(itemId: itemId, typeId: .none), level: 0, isShown: false)
    }

    /// §5.44: closing the parent folder is an explicit close, which a search respects.
    @Test("Closing a row's parent folder marks it explicitly closed")
    func parentToggleMarksExplicitClose() {
        let folder = row()
        folder.isOpen = true
        let child = row()
        child.parentId = folder.id
        let model = FolderListModel(navigationModel: ModuleNavigationModel())
        model.list = [folder, child]
        model.cacheListModels[folder.id] = folder
        let controller = FakeFolderListController(listModel: model)

        controller.toggleParentFolder(item: child)

        #expect(!folder.isOpen)
        #expect(folder.wasExplicitlyClosed)
    }

    /// §5.44: a nested folder row's id is its entry id, not the item id.
    @Test("A nested folder row is found by its row id")
    func nestedFolderRowIsFoundByRowId() {
        let nested = row()
        nested.canOpen = true
        let model = FolderListModel(navigationModel: ModuleNavigationModel())
        model.list = [nested]
        let controller = FakeFolderListController(listModel: model)

        #expect(nested.id != nested.source.itemId)
        #expect(controller.canOpenFolder(itemId: nested.id))
    }
}

// MARK: - §5 Lows: files

#if !os(tvOS)
@MainActor
@Suite("Code audit 31: files")
struct CodeAudit31FileTests {
    /// §5.46: the merge and the repair must keep the same entry of a member listed twice.
    @Test("Merge and dedupe keep the same survivor")
    func mergeAndDedupeAgree() throws {
        struct Entry { let id: UUID; let name: String; let childId: UUID }
        let child = UUID()
        let small = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let large = try #require(UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001"))
        let renamed = Entry(id: small, name: "Zeta", childId: child)
        let stale = Entry(id: large, name: "Alpha", childId: child)

        let merged = FolderEntryMerge.merged(local: [renamed], remote: [stale], id: \.id, name: \.name, childId: \.childId)
        let deduped = FolderEntryMerge.deduplicated([stale, renamed], id: \.id, childId: \.childId)

        #expect(merged.map(\.id) == [small])
        #expect(deduped?.map(\.id) == [small])
    }

    /// §5.46: a multi-file drop handed files of other types on.
    @Test("A dropped file of another type is not accepted")
    func dropFiltersByType() {
        #expect(!FileDropDelegate.accepts(URL(filePath: "/nowhere/notes.txt"), types: [.image]))
        #expect(FileDropDelegate.accepts(URL(filePath: "/nowhere/map.png"), types: [.image]))
    }

    /// §5.46: a drop with no file reported success.
    @Test("A drop without a loadable file is not accepted")
    func emptyDropIsRejected() {
        let delegate = FileDropDelegate(for: [.image]) { _ in }
        #expect(!delegate.receiveDrop(itemProviders: [NSItemProvider()]))
    }
}
#endif

// MARK: - §5 Lows: links and import

@MainActor
@Suite("Code audit 31: links and import")
struct CodeAudit31LinkImportTests {
    /// §5.47: a name that starts with a number is a name, not a roll range.
    @Test("Quick Link offers names that start with a number")
    func quickLinkKeepsNumberedNames() {
        let candidates = QuickLinkScanner.candidates(
            tableId: UUID(), module: .table,
            entries: [(id: UUID(), name: "2 Wolves"), (id: UUID(), name: "5-10")]
        )
        #expect(candidates.map(\.reference) == ["2 Wolves"])
    }

    /// §5.47: a real entity after a bare `&` is decoded.
    @Test("An entity after a bare ampersand is decoded")
    func entityAfterBareAmpersand() {
        #expect(FoundryTextDecoder.decodedText("Salt & Pepper &amp; more") == "Salt & Pepper & more")
    }

    /// §5.47: mixed numeric and text keys sort the same way every time.
    @Test("Mixed keys sort numbers first, then text")
    func mixedKeysSortStrictly() {
        let keys = ["10", "1a", "9", "b", "2", "100", "1x"]
        let object = FoundryJSONValue.object(Dictionary(uniqueKeysWithValues: keys.map { ($0, FoundryJSONValue.string($0)) }))

        let components = FoundryValueHierarchy.nodes(from: object).map(\.component)

        #expect(components == ["2", "9", "10", "100", "1a", "1x", "b"])
    }

    /// §5.47: parentheses in a link URL ended the markdown link early.
    @Test("An intent link with parentheses stays one markdown link")
    func intentLinkWithParentheses() {
        var text = AttributedString("Dragon")
        text.link = URL(string: "https://example.com/wiki/Dragon_(monster)")

        #expect(intentMarkdown(from: text) == "[Dragon](https://example.com/wiki/Dragon_%28monster%29)")
    }
}

// MARK: - §5 Bugs: editors

@MainActor
@Suite("Code audit 31: editors")
struct CodeAudit31EditorTests {
    /// §5.11: the typed text is taken over when the field loses focus, not only on Return.
    @Test("Committing typed text keeps it inside the range and saves once")
    func commitTakesTypedValue() {
        var saved: [Double] = []
        let model = EditIdentifierModel<Double>(value: 2) { _, value in saved.append(value) }

        model.commit(text: "7", range: 0...10, wholeNumbers: true)
        #expect(model.value == 7)
        #expect(saved == [7])

        model.commit(text: "70", range: 0...10, wholeNumbers: true)
        #expect(model.value == 10)

        model.commit(text: "seven", range: 0...10, wholeNumbers: true)
        #expect(model.value == 10, "text that is not a number keeps the value")
    }
    /// §5.12: after a link drop saved the typing, the stored entry with the link replaces it.
    @Test("After the typing was saved by a drop, the entry with the link replaces the editor text")
    func droppedLinkReplacesSavedTyping() {
        let model = TextEditModel(linkRegisterController: nil)
        let source = ItemRowModel(itemId: UUID(), entryId: UUID(), typeId: .adventure)
        model.reset(entry: SimpleEntryModel(name: "Hall", content: "Old"), source: source)
        model.text = "Old more"

        model.markSaved()
        model.sync(entry: SimpleEntryModel(name: "Hall", content: "Old more [Map](RPG://MAP/2/1)"), source: source)

        #expect(model.text == "Old more [Map](RPG://MAP/2/1)")
        #expect(!model.isDirty)
    }
    /// §5.13: a viewer sheet scrolls its own list.
    @Test("A viewer sheet's scroll request goes to its own editor model")
    func viewerScrollsItself() {
        let itemId = UUID()
        let rootModel = SheetRootModel(
            rootManager: ItemRootController.fake.rootManager!,
            linkControllable: FakeLinkController.fake,
            sheetControllable: FakeSheetController.fake,
            sheetModel: SheetModel(source: ItemRowModel(itemId: itemId, typeId: .adventure), level: 0, name: "Root", description: "", entries: []),
            isEditor: false
        )
        let entryId = UUID()

        rootModel.setScrollEntryId(source: ItemRowModel(itemId: itemId, typeId: .adventure), entryId: entryId)

        #expect(rootModel.editorModel.scrollEntryId == entryId)
    }
    /// §5.29: a draft deleted during the stream stays deleted; the drafts still shown keep their instance.
    @Test("A later extraction snapshot does not bring back a deleted draft")
    func deletedDraftStaysDeleted() {
        let root = SheetModel(source: ItemRowModel(itemId: UUID(), typeId: .adventure), level: 0, name: "Root", description: "", entries: [])
        let rootModel = SheetRootModel(
            rootManager: ItemRootController.fake.rootManager!,
            linkControllable: FakeLinkController.fake,
            sheetControllable: FakeSheetController.fake,
            sheetModel: root,
            isEditor: true
        )
        func draft(_ name: String) -> SheetModel {
            let entry = SheetModel(source: ItemRowModel(itemId: UUID(), typeId: .adventure), name: name, description: "", entries: [])
            entry.isGeneratedAnswer = true
            return entry
        }
        rootModel.beginAIDrafts()
        let first = draft("Innkeeper")
        rootModel.mergeAIGenerated([first])

        rootModel.removeEntry(entryModel: first, from: root)
        let second = draft("Bard")
        rootModel.mergeAIGenerated([first, second])
        rootModel.mergeAIGenerated([draft("Innkeeper"), draft("Bard, final")])

        #expect(root.aiGeneratedEntries.count == 1)
        #expect(root.aiGeneratedEntries.first === second)
        #expect(second.name == "Bard, final")
    }
    /// §5.45: an action right after a keystroke must see that keystroke.
    @Test("Flushing takes the typed text before the debounce")
    func flushTakesTypedText() {
        let model = TextEditModel(linkRegisterController: LinkRegisterController(root: nil))
        model.attributedText = AttributedString("Goblin\nOrc")
        model.updateLinks()

        model.flushPendingText()

        #expect(model.text == "Goblin\nOrc")
    }

    /// §5.45: the duplicate check of the tag editor ignores case.
    @Test("A tag that differs only in case is not added twice")
    func tagDuplicateIgnoresCase() {
        #expect(AddTagsEditor.addingTag("lebensmittel", to: ["Lebensmittel"]) == nil)
        #expect(AddTagsEditor.addingTag(" dungeon ", to: ["CAVE"]) == ["CAVE", "DUNGEON"])
    }

    /// §5.45: `.tags == .tags` was false.
    @Test("Single review kinds compare equal to themselves")
    func reviewKindTagsEqual() {
        #expect(SingleReviewKind.tags == .tags)
        #expect(SingleReviewKind.picker(options: ["A"]) != .picker(options: ["B"]))
    }

    /// §5.45: a backdrop tap asks first only when something changed.
    @Test("The header editor sees a change, not a trailing space")
    func headerEditorChanges() {
        let initial = ItemHeaderEditorView.InitialValues(name: "Goblin", description: "Small", category: .all, tags: [])
        #expect(!initial.hasChanges(name: "Goblin ", description: "Small", category: .all, tags: []))
        #expect(initial.hasChanges(name: "Goblin", description: "Small, green", category: .all, tags: []))
    }

    /// §5.43: an editor that saves on every value change must not save its own reset.
    @Test("A reset is not saved as a user change; a later user change is")
    func resetIsNotAUserChange() {
        var saved: [Double] = []
        let model = EditIdentifierModel<Double>(value: 0)
        model.reset(valueId: UUID(), value: 40) { _, value in saved.append(value) }

        model.saveUserChange()
        #expect(saved.isEmpty)

        model.value = 55
        model.saveUserChange()
        model.reset(valueId: model.valueId, value: 40) { _, value in saved.append(value) }
        model.saveUserChange()
        #expect(saved == [55])
    }
}

// MARK: - §5 Bugs: links

@MainActor
@Suite("Code audit 31: links")
struct CodeAudit31LinkTests {
    /// §5.4: an unescaped `[` before a link is not part of its label. The scanner took it in, the
    /// editor wrote `[note \[Goblin](…)` back, and every settle grew the text again.
    @Test("A stray bracket before a link stays outside its label")
    func strayBracketStaysOutsideLabel() {
        let link = LinkBuilder.markdown(name: "Goblin", module: .value, itemId: UUID())

        let found = LinkReplaceController.links(for: "see [note \(link)")

        #expect(found.count == 1)
        #expect(found.first?.name == "Goblin")
    }
}

// MARK: - §5 Bugs: Foundry

@Suite("Code audit 31: Foundry import")
struct CodeAudit31FoundryTests {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "CodeAudit31Foundry-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// §5.1: in LevelDB, a journal page is its own record. Its image must be collected too.
    @Test("Assets of LevelDB embedded documents are collected")
    func levelDBEmbeddedDocumentAssetsAreCollected() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = Data(#"{"_id":"j","name":"Handouts","pages":["p"]}"#.utf8)
        let page = Data(#"{"_id":"p","name":"Map","type":"image","src":"img/map.webp"}"#.utf8)
        let table = FoundryLevelDBFixture.table(records: [
            FoundryLevelDBRecord(key: "!journal!j", sequence: 1, operation: .value, value: journal),
            FoundryLevelDBRecord(key: "!journal.pages!j.p", sequence: 2, operation: .value, value: page),
        ])
        try table.write(to: directory.appending(path: "000001.ldb"))

        let package = try await FoundryVTTImportReader().read(from: directory)

        #expect(package.allDocuments.contains { $0.documentType == .journalEntryPage })
        #expect(package.resources.contains { $0.logicalPath == "img/map.webp" })
    }

    /// §5.2: a Folder's `type` names the kind of document it holds, not its own type.
    @Test("A bridge folder whose type names a document kind stays a folder")
    func bridgeFolderStaysFolder() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "world.mrpgfoundry")
        let lines = [
            #"{"record":"manifest","format":"masterrpg-foundry-bridge","version":1,"exportedAt":"2026-07-20T00:00:00Z","foundryVersion":"14.0","source":{"kind":"world","id":"demo","title":"Demo","systemID":"ds4","systemVersion":"2"},"documentCount":2,"assetCount":0}"#,
            #"{"record":"document","collection":"folders","documentType":"Folder","uuid":"Folder.f","parentUUID":null,"data":{"_id":"f","name":"Heroes","type":"Actor"}}"#,
            #"{"record":"document","collection":"actors","documentType":"Actor","uuid":"Actor.a","parentUUID":null,"data":{"_id":"a","name":"Hero","type":"character","folder":"f","system":{},"items":[]}}"#,
            #"{"record":"end","documentCount":2,"assetCount":0}"#,
        ]
        try Data(lines.joined(separator: "\n").utf8).write(to: url)

        let package = try await FoundryVTTImportReader().read(from: url)

        #expect(package.folders.map(\.name) == ["Heroes"])
        #expect(package.documents.map(\.name) == ["Hero"])
    }
}

/// CODE_AUDIT_31 §8.4: a chip wider than the container overflowed it.
@Suite("Code audit 31: flow layout")
struct CodeAudit31FlowLayoutTests {
    @Test("A chip wider than the container is narrowed to it")
    func longChipFitsContainer() {
        let result = FlowLayout.FlowResult(
            in: 100,
            sizes: [CGSize(width: 40, height: 20), CGSize(width: 300, height: 20)],
            spacing: 8
        )

        #expect(result.frames.map(\.maxX).allSatisfy { $0 <= 100 })
        #expect(result.frames[1].minX == 0)
        #expect(result.size.width <= 100)
    }
}
#endif
