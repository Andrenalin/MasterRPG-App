// @copyright André Trettin

#if canImport(Testing)
@testable import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import AdventureRPG
@testable import CharacterRPG

@MainActor
struct SheetControllerTests {
    func rootManager(for root: AdventureRootModel) throws -> RootManager {
        try #require(root.rootManager)
    }

    func adventureRootController(for root: AdventureRootModel) throws -> ItemRootController {
        let rootManager = try rootManager(for: root)
        return try #require(rootManager.itemRootController(for: .adventure))
    }

    /// An adventure with two scenes, the first of which links to a second adventure.
    private func makeLinkedAdventure(in root: AdventureRootModel) throws -> (adventureId: UUID, linkedId: UUID, rumorsId: UUID, arrivalId: UUID) {
        let ids = (adventureId: UUID(), linkedId: UUID(), rumorsId: UUID(), arrivalId: UUID())
        root.itemController.replace(model: AdventureModel(id: ids.linkedId, name: "Side quest"), isInsert: true)
        let link = root.linkController.generateLink(itemId: ids.linkedId)
        let entries = [
            AdventureEntryModel.fixture(id: ids.rumorsId, name: "Rumors", content: "Heard in the inn \(link)"),
            AdventureEntryModel.fixture(id: ids.arrivalId, name: "Arrival", content: "At the gate")
        ]
        root.itemController.replace(model: AdventureModel(id: ids.adventureId, name: "Main", entries: entries), isInsert: true)
        root.linkController.validateLinks(on: ids.adventureId)
        try #require(root.itemController.itemSync(for: ids.adventureId)?.entries.count == 2)
        return ids
    }

    @Test func adventureSheetBasic() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let model = sut.sheet(root: try rootManager(for: root), itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.isShown == true)
        #expect(model.level == 0)
        #expect(model.sheetType == .item)
        #expect(model.source.itemId == itemId)
        #expect(!model.name.isEmpty)
    }

    @Test("An adventure with a photo shows it inline; one without shows none")
    func adventureSheetWithPhoto() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sut = SheetController(itemController: root.itemController)
        // Set after `validateLinks`, which clears a photo that does not exist.
        let photoId = UUID()
        root.itemController.itemOrEmpty(for: fixture.adventureId).photoId = photoId

        let model = sut.sheet(root: try rootManager(for: root), itemId: fixture.adventureId, destination: nil, level: 0, isShown: true, isEditor: false)
        let linked = sut.sheet(root: try rootManager(for: root), itemId: fixture.linkedId, destination: nil, level: 0, isShown: true, isEditor: false)

        let photo = try #require(model.inlineEntries.first)
        #expect(model.inlineEntries.count == 1)
        #expect(photo.sheetType == SheetModelType.photo)
        #expect(photo.source.itemId == photoId)
        #expect(photo.level == 0)
        #expect(linked.inlineEntries.isEmpty)
    }

    @Test("The sheet has one row per scene, in order")
    func adventureSheetEntries() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sut = SheetController(itemController: root.itemController)

        let model = sut.sheet(root: try rootManager(for: root), itemId: fixture.adventureId, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.entries.map(\.source.entryId) == [fixture.rumorsId, fixture.arrivalId])
        #expect(model.entries.map(\.name) == ["Rumors", "Arrival"])
        #expect(model.entries.allSatisfy { $0.level == 0 })
    }

    @Test("A linked adventure is one hidden, folded sheet a level down")
    func adventureSheetWithLinks() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sut = SheetController(itemController: root.itemController)

        let entries = sut.sheetEntries(root: try rootManager(for: root), itemId: fixture.adventureId, level: 0, moduleDepth: 0, isEditor: false)

        try #require(entries.count == 2)
        #expect(entries[0].entries.count == 1)
        let link = try #require(entries[0].entries.first)
        #expect(link.source.itemId == fixture.linkedId)
        #expect(link.source.typeId == NetworkModules.adventure)
        #expect(link.isShown == false) // Links default to hidden
        #expect(link.level == 1)
        #expect(link.isFolded)
        #expect(entries[1].entries.isEmpty)
    }

    @Test func duplicateOrcLinksRemainDistinctInEditorAndSheet() async throws {
        // Given
        let root = try await MockRoot.importTestData()
        let rootManager = try rootManager(for: root)
        let orc = ValueModel(
            id: UUID(),
            name: "Orc",
            description: "A fierce orc",
            category: .character
        )
        root.characterRoot.editController.save(updated: orc, message: "Add Orc", forceSave: false)

        let entry = AdventureEntryModel.fixture(name: "Encounter", content: "")
        let adventure = AdventureModel(
            id: UUID(),
            name: "Orc Encounter",
            entries: [entry]
        )
        root.editController.save(updated: adventure, message: "Add Adventure", forceSave: false)

        // When
        for _ in 0..<2 {
            root.editController.add(
                link: "Orc",
                module: .value,
                itemId: orc.id,
                entryId: nil,
                destinationItemId: adventure.id,
                destinationEntryId: entry.id,
                forceSave: false
            )
        }

        // Then
        let updatedEntry = root.itemController.itemOrEmpty(for: adventure.id)[entry.id]
        let parsedLinks = LinkReplaceController.links(for: updatedEntry.content)
        #expect(parsedLinks.count == 2)
        #expect(parsedLinks.map(\.name) == ["Orc", "Orc"])
        #expect(parsedLinks.map(\.itemId) == [orc.id, orc.id])
        #expect(parsedLinks.map(\.linkNumber) == [0, 1])

        let source = ItemRowModel(
            itemId: adventure.id,
            entryId: entry.id,
            typeId: .adventure
        )
        let registeredLinks = root.linkRegisterController.linksFrom(source: source)
            .filter(\.isSheetLink)
        #expect(registeredLinks.count == 2)
        #expect(Set(registeredLinks.map(\.id)).count == 2)
        #expect(registeredLinks.map(\.linkNumber) == [0, 1])

        let textEditModel = TextEditModel(
            linkRegisterController: root.linkRegisterController
        )
        textEditModel.reset(entry: updatedEntry, source: source)
        #expect(textEditModel.links.count == 2)
        #expect(Set(textEditModel.links.map(\.id)).count == 2)
        #expect(String(textEditModel.attributedText.characters) == "Orc Orc")
        textEditModel.resetText()
        #expect(textEditModel.text == updatedEntry.content)

        let sheetRootModel = SheetRootModel(
            rootManager: rootManager,
            linkControllable: try adventureRootController(for: root).linkControllable,
            sheetControllable: SheetController(itemController: root.itemController),
            itemId: adventure.id,
            isEditor: false
        )
        let entrySheet = try #require(
            sheetRootModel.sheetModel.entries.first {
                $0.source.entryId == entry.id
            }
        )
        let orcSheets = entrySheet.entries.filter {
            $0.source.itemId == orc.id && $0.source.typeId == .value
        }
        #expect(orcSheets.count == 2)
        #expect(Set(orcSheets.map(\.id)).count == 2)
        #expect(orcSheets.map(\.linkNumber) == [0, 1])
        #expect(orcSheets.allSatisfy { !$0.isShown })

        sheetRootModel.toggle(
            id: .entryContent(entry.id),
            itemId: orc.id,
            module: .value,
            linkNumber: 0
        )
        #expect(orcSheets[0].isShown)
        #expect(!orcSheets[1].isShown)

        sheetRootModel.toggle(
            id: .entryContent(entry.id),
            itemId: orc.id,
            module: .value,
            linkNumber: 1
        )
        #expect(orcSheets[0].isShown)
        #expect(orcSheets[1].isShown)

        sheetRootModel.toggle(
            id: .entryContent(entry.id),
            itemId: orc.id,
            module: .value,
            linkNumber: 0
        )
        #expect(!orcSheets[0].isShown)
        #expect(orcSheets[1].isShown)
    }

    @Test func adventureSheetIsShownPropagation() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let modelShown = sut.sheet(root: try rootManager(for: root), itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)
        #expect(modelShown.isShown == true)

        let modelHidden = sut.sheet(root: try rootManager(for: root), itemId: itemId!, destination: nil, level: 0, isShown: false, isEditor: false)
        #expect(modelHidden.isShown == false)
    }

    @Test func adventureSheetOnlyMaterializesRootLevel() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let modelFolded = sut.sheet(root: try rootManager(for: root), itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 1, isEditor: false)
        #expect(modelFolded.isFolded == true)
        #expect(modelFolded.entries.isEmpty)

        let modelNotFolded = sut.sheet(root: try rootManager(for: root), itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 0, isEditor: false)
        #expect(modelNotFolded.isFolded == false)

        // Test isFolded in editor mode at level > 0
        let modelFoldedEditor = sut.sheet(root: try rootManager(for: root), itemId: itemId!, destination: nil, level: 1, isShown: true, moduleDepth: 0, isEditor: true)
        #expect(modelFoldedEditor.isFolded == true)
        #expect(modelFoldedEditor.entries.isEmpty)
    }

    @Test func linkedAdventureMaterializesWhenUnfolded() async throws {
        let root = try await MockRoot.importTestData()
        let rootManager = try rootManager(for: root)
        let childEntry = AdventureEntryModel.fixture(name: "Child scene", content: "Child content")
        let child = AdventureModel(
            id: UUID(),
            name: "Child Adventure",
            entries: [childEntry]
        )
        let parentEntry = AdventureEntryModel.fixture(
            name: "Child Adventure",
            content: "Open the child adventure",
            adventureId: child.id
        )
        let parent = AdventureModel(
            id: UUID(),
            name: "Parent Adventure",
            entries: [parentEntry]
        )
        root.itemController.replace(model: child, isInsert: true)
        root.itemController.replace(model: parent, isInsert: true)

        let sut = SheetController(itemController: root.itemController)
        let parentSheet = sut.sheet(
            root: rootManager,
            itemId: parent.id,
            destination: nil,
            level: 0,
            isShown: true,
            moduleDepth: 0,
            isEditor: false
        )
        let groupSheet = try #require(parentSheet.entries.first)
        let linkedSheet = try #require(groupSheet.entries.first)

        #expect(linkedSheet.source.itemId == child.id)
        #expect(linkedSheet.isFolded)
        #expect(linkedSheet.entries.isEmpty)

        sut.unfold(root: rootManager, sheetModel: linkedSheet, isEditor: true)

        #expect(!linkedSheet.isFolded)
        #expect(linkedSheet.entries.map(\.source.entryId) == [childEntry.id])
    }

    @Test func adventureSheetDestination() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let destination = ItemRowModel(itemId: Foundation.UUID(), typeId: NetworkModules.adventure)
        let model = sut.sheet(root: try rootManager(for: root), itemId: itemId!, destination: destination, level: 0, isShown: true, isEditor: false)

        #expect(model.destination.itemId == destination.itemId)
    }

    @Test("A search keeps which rows are shown")
    func searchPreservesIsShownState() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sheetModel = SheetRootModel(rootManager: try rootManager(for: root), linkControllable: try adventureRootController(for: root).linkControllable, sheetControllable: SheetController(itemController: root.itemController), itemId: fixture.adventureId, isEditor: false)
        try #require(sheetModel.sheetModel.entries.count == 2)
        sheetModel.sheetModel.entries[0].isShown = true
        sheetModel.sheetModel.entries[1].isShown = false

        sheetModel.searchText = "Arrival"
        #expect(sheetModel.sheetModel.entries.map(\.isHidden) == [true, false])
        #expect(sheetModel.sheetModel.entries.map(\.isShown) == [true, false])

        sheetModel.searchText = ""
        #expect(sheetModel.sheetModel.entries.map(\.isHidden) == [false, false])
        #expect(sheetModel.sheetModel.entries.map(\.isShown) == [true, false])
    }

    @Test("A new sheet hides no row")
    func searchDoesNotRestoreOnInitialization() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sheetModel = SheetRootModel(rootManager: try rootManager(for: root), linkControllable: try adventureRootController(for: root).linkControllable, sheetControllable: SheetController(itemController: root.itemController), itemId: fixture.adventureId, isEditor: false)
        try #require(sheetModel.sheetModel.entries.count == 2)
        #expect(sheetModel.sheetModel.entries.allSatisfy { !$0.isHidden })
    }

    @Test("Clearing an empty search changes nothing; clearing a search restores the rows")
    func searchRestoresStateOnlyAfterActiveSearch() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sheetModel = SheetRootModel(rootManager: try rootManager(for: root), linkControllable: try adventureRootController(for: root).linkControllable, sheetControllable: SheetController(itemController: root.itemController), itemId: fixture.adventureId, isEditor: false)
        try #require(sheetModel.sheetModel.entries.count == 2)
        sheetModel.sheetModel.entries[0].isShown = true
        sheetModel.sheetModel.entries[1].isShown = false

        sheetModel.searchText = ""
        #expect(sheetModel.sheetModel.entries.map(\.isShown) == [true, false])

        sheetModel.searchText = "Arrival"
        sheetModel.searchText = ""
        #expect(sheetModel.sheetModel.entries.map(\.isShown) == [true, false])
        #expect(sheetModel.sheetModel.entries.allSatisfy { !$0.isHidden })
    }

    @Test("Moving a row keeps which rows are shown")
    func moveEntryPreservesIsShownState() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sheetModel = SheetRootModel(rootManager: try rootManager(for: root), linkControllable: try adventureRootController(for: root).linkControllable, sheetControllable: SheetController(itemController: root.itemController), itemId: fixture.adventureId, isEditor: false)
        try #require(sheetModel.sheetModel.entries.count == 2)
        let first = sheetModel.sheetModel.entries[0]
        let second = sheetModel.sheetModel.entries[1]
        first.isShown = true
        second.isShown = false

        sheetModel.moveEntry(entryModel: first, in: sheetModel.sheetModel, up: false)

        #expect(sheetModel.sheetModel.entries.map(\.source.entryId) == [fixture.arrivalId, fixture.rumorsId])
        #expect(first.isShown)
        #expect(!second.isShown)
    }

    @Test("A match in a linked sheet opens its row, and clearing closes it again")
    func searchExpandsParentWhenChildMatches() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sheetModel = SheetRootModel(rootManager: try rootManager(for: root), linkControllable: try adventureRootController(for: root).linkControllable, sheetControllable: SheetController(itemController: root.itemController), itemId: fixture.adventureId, isEditor: false)
        let parent = try #require(sheetModel.sheetModel.entries.first)
        let child = try #require(parent.entries.first)
        try #require(child.name.contains("Side quest"))
        parent.isShown = false

        sheetModel.searchText = "Side quest"

        #expect(parent.isShown)
        #expect(!parent.isHidden)

        sheetModel.searchText = ""

        #expect(!parent.isShown)
        #expect(!parent.isHidden)
    }

    @Test("Several searches return to the state before the first one")
    func searchPreservesOriginalStateAcrossMultipleSearches() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makeLinkedAdventure(in: root)
        let sheetModel = SheetRootModel(rootManager: try rootManager(for: root), linkControllable: try adventureRootController(for: root).linkControllable, sheetControllable: SheetController(itemController: root.itemController), itemId: fixture.adventureId, isEditor: false)
        let parent = try #require(sheetModel.sheetModel.entries.first)
        try #require(!parent.entries.isEmpty)
        parent.isShown = false

        sheetModel.searchText = "Side quest"
        #expect(parent.isShown)
        sheetModel.searchText = "Side quest nothing has this"
        sheetModel.searchText = ""
        #expect(!parent.isShown)

        sheetModel.searchText = "Side quest"
        #expect(parent.isShown)
        sheetModel.searchText = ""
        #expect(!parent.isShown)
    }

    @Test func adventureUpdateRefreshesChangedFieldsAndEntries() async throws {
        let root = try await MockRoot.importTestData()
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()
        let originalPhotoId = UUID()
        let updatedPhotoId = UUID()
        let keptEntry = AdventureEntryModel.fixture(name: "Old Beat", content: "Old text")
        let removedEntry = AdventureEntryModel.fixture(name: "Removed Beat", content: "Gone")

        root.itemController.replace(
            model: AdventureModel(
                id: itemId,
                name: "Old Adventure",
                description: "Old description",
                photoId: originalPhotoId,
                entries: [keptEntry, removedEntry]
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: try rootManager(for: root), itemId: itemId, destination: nil, level: 0, isShown: true, isEditor: false)

        var updatedEntry = keptEntry
        updatedEntry.name = "Updated Beat"
        updatedEntry.content = "Updated text"
        let newEntry = AdventureEntryModel.fixture(name: "New Beat", content: "Fresh text")
        let item = root.itemController.itemOrEmpty(for: itemId)
        item.name = "Updated Adventure"
        item.description = "Updated description"
        item.photoId = updatedPhotoId
        item.entries = [updatedEntry, newEntry]

        sut.update(root: try rootManager(for: root), sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Updated Adventure")
        #expect(sheetModel.description == "Updated description")
        #expect(sheetModel.inlineEntries.map(\.source.itemId) == [updatedPhotoId])
        #expect(sheetModel.entries.map(\.source.entryId).contains(keptEntry.id))
        #expect(!sheetModel.entries.map(\.source.entryId).contains(removedEntry.id))
        #expect(sheetModel.entries.map(\.source.entryId).contains(newEntry.id))
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.name == "Updated Beat")
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.description == "Updated text")
    }

    @Test func adventureUpdateRefreshesEntryConvertedToGroup() async throws {
        let root = try await MockRoot.importTestData()
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()
        let entry = AdventureEntryModel.fixture(name: "Rumors", content: "A collection of rumors.")

        root.itemController.replace(
            model: AdventureModel(id: itemId, name: "Adventure", description: "", entries: [entry]),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: try rootManager(for: root), itemId: itemId, destination: nil, level: 0, isShown: true, isEditor: false)
        let entrySheet = try #require(sheetModel.entries.first(where: { $0.source.entryId == entry.id }))
        #expect(entrySheet.sheetType == .item)

        let groupId = await root.editController.convertToGroup(itemId: itemId, entryId: entry.id, existingItemId: nil, forceSave: false)

        sut.update(root: try rootManager(for: root), sheetModel: sheetModel, isEditor: false)

        let updatedEntrySheet = try #require(sheetModel.entries.first(where: { $0.source.entryId == entry.id }))
        #expect(updatedEntrySheet.sheetType == .group, "Converting an entry to a group must refresh its sheetType")
        #expect(updatedEntrySheet.entries.contains(where: { $0.source.itemId == groupId }), "Converting an entry to a group must surface the new group's nested sheet")
    }

    @Test func convertToGroupResetsCachedLinkHighlightTextModel() async throws {
        let root = try await MockRoot.importTestData()
        let itemId = UUID()
        let entry = AdventureEntryModel.fixture(name: "Rumors", content: "A collection of rumors.")

        root.itemController.replace(
            model: AdventureModel(id: itemId, name: "Adventure", description: "", entries: [entry]),
            isInsert: true
        )

        let sheetController = SheetController(itemController: root.itemController)
        let sheetRootModel = SheetRootModel(
            rootManager: try rootManager(for: root),
            linkControllable: try adventureRootController(for: root).linkControllable,
            sheetControllable: sheetController,
            itemId: itemId,
            isEditor: false
        )

        // Simulate the row already having been rendered (and its name text cached) before conversion.
        let nameModel = sheetRootModel.linkTextModel(for: .entry(entry.id), text: "Rumors")
        #expect(nameModel.text == "Rumors")

        let groupId = await sheetRootModel.convertEntryToGroup(
            source: ItemRowModel(itemId: itemId, entryId: entry.id, typeId: .adventure),
            existingItemId: nil
        )
        #expect(groupId != nil)

        // The cached model must pick up the new link text on its own, without requiring the
        // owning view to be torn down and rebuilt.
        #expect(nameModel.text != "Rumors", "Cached LinkHighlightTextModel must be reset after converting an entry to a group")
        #expect(nameModel.text.contains("\(URL.appScheme)://"), "Cached LinkHighlightTextModel must reflect the entry's new link text")
    }

    @Test func adventureUpdateLeavesFoldedEntriesCollapsed() async throws {
        let root = try await MockRoot.importTestData()
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()

        root.itemController.replace(
            model: AdventureModel(
                id: itemId,
                name: "Folded Adventure",
                description: "Folded description",
                entries: [AdventureEntryModel.fixture(name: "Hidden", content: "Hidden text")]
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: try rootManager(for: root), itemId: itemId, destination: nil, level: 0, isShown: true, moduleDepth: 4, isEditor: false)
        root.itemController.itemOrEmpty(for: itemId).name = "Folded Updated"

        sut.update(root: try rootManager(for: root), sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Folded Updated")
        #expect(sheetModel.isFolded)
        #expect(sheetModel.entries.isEmpty)
    }
}
#endif
