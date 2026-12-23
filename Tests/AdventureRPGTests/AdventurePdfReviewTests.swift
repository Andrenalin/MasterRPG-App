// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
@testable import CoreRPG
import CoreGraphics
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
import MapRPG
import PdfRPG
import RPGResourcesDebug
import PhotoRPG
import TableRPG

/// The review after "New Adventure from PDF": what it shows, and what delete and rename do to the Adventure.
@MainActor
@Suite("Adventure PDF review")
struct AdventurePdfReviewTests {
    // MARK: - Pure

    @Test("A link is taken out with the separator next to it")
    func removingLink() {
        let a = "[A](x://a)"
        let b = "[B](x://b)"
        #expect(AdventurePdfReviewController.removing(a, from: "Text\n\n\(a) · \(b)") == "Text\n\n\(b)")
        #expect(AdventurePdfReviewController.removing(b, from: "Text\n\n\(a) · \(b)") == "Text\n\n\(a)")
        #expect(AdventurePdfReviewController.removing(a, from: a) == "")
        #expect(AdventurePdfReviewController.removing(a, from: "No link") == "No link")
    }

    @Test("A place on the page is drawn upside down: the PDF origin is at the bottom")
    func areaFrame() {
        let page = CGSize(width: 100, height: 200)
        let frame = PdfAreasOverlay.frame(of: CGRect(x: 10, y: 20, width: 30, height: 40), pageSize: page, in: CGSize(width: 50, height: 100))
        #expect(frame == CGRect(x: 5, y: 70, width: 15, height: 20))
        #expect(PdfAreasOverlay.frame(of: .init(x: 0, y: 0, width: 1, height: 1), pageSize: .zero, in: .init(width: 10, height: 10)) == .zero)
    }

    // MARK: - Import and review

    static func tableContent(pictures: [AdventurePicture] = []) -> PdfAdventureContent {
        let sections = [
            AdventureTextSection(title: "Die Halle", content: "Eine große Halle.", firstPage: 3, lastPage: 3),
            AdventureTextSection(title: "Zufallsbegegnungen", content: "1-10: Wölfe\n\n11-20: Bären", firstPage: 4, lastPage: 4)
        ]
        let table = PdfExtractedTable(
            name: "Zufallsbegegnungen am Turm", detail: "", die: "W20",
            rows: [PdfTableRow(key: "1-10", content: "Wölfe", rolls: 1...10), PdfTableRow(key: "11-20", content: "Bären", rolls: 11...20)],
            page: 4, issues: []
        )
        return PdfAdventureContent(
            name: "Der Turm",
            text: AdventureText(sections: sections, report: AdventurePdfImportTests.report()),
            pictures: pictures,
            tables: PdfTableContent(name: "Der Turm", tables: [table])
        )
    }

    @Test("The import tells every entry and table it made, with its page")
    func reviewItems() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())

        let tables = result.items.filter { $0.kind == .table }
        #expect(tables.count == 1)
        #expect(tables.first?.page == 4)
        #expect(tables.first?.link != nil)
        #expect(tables.first?.sourceText.contains("Wölfe") == true)
        let entries = result.items.filter { $0.kind == .entry }
        #expect(entries.map(\.name) == ["Die Halle"])
        #expect(entries.first?.page == 3)
    }

    @Test("Deleting a table deletes it, takes its link out and gives its text back to the Adventure")
    func deleteTable() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let link = try #require(table.link)
        let before = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(before.entries.contains { $0.content.contains(link) })

        let controller = AdventurePdfReviewController(root: root)
        await controller.delete(table, adventureId: result.adventureId)

        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) == nil)
        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(!after.entries.contains { $0.content.contains(link) })
        #expect(after.entries.contains { $0.content.contains("Wölfe") })
    }

    @Test("The list groups the items by type: Photos, Tables, Characters, Maps, then the Adventure")
    func listGroups() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        #expect(model.groups.map(\.kind) == [.table, .entry])
        #expect(model.groups.first?.items.count == 1)
        #expect(AdventureReviewItem.Kind.allCases == [.photo, .table, .character, .map, .entry])
    }

    @Test("An item marked as removed stays until Done; switching it back keeps it; Done deletes the marked ones with their links")
    func removeMarked() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let link = try #require(table.link)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        model.setRemoved(true, for: table)
        #expect(model.isRemoved(table))
        #expect(model.removedCount == 1)
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) != nil)

        model.toggleRemoved(table)
        #expect(!model.isRemoved(table))
        await model.removeMarked()
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) != nil)

        model.setRemoved(true, for: table)
        await model.removeMarked()

        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) == nil)
        #expect(!model.items.contains { $0.id == table.id })
        #expect(model.removedCount == 0)
        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(!after.entries.contains { $0.content.contains(link) })
        #expect(after.entries.contains { $0.content.contains("Wölfe") })
    }

    @Test("The cleaner of Done takes links to deleted items out of the entries, also ones the review did not delete itself")
    func cleanerRemovesDeadLinks() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let link = try #require(table.link)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        // The Table is deleted behind the review's back, a link in the middle of a text and a line of links stay behind.
        await root.tableRoot.editControllable.delete(itemId: tableId)
        let controller = AdventurePdfReviewController(root: root)
        controller.changeEntries(of: result.adventureId) { entries in
            entries.append(AdventureEntryModel(id: UUID(), name: "Alt", content: "Siehe \(link) für Würfe.\n\n\(link) · \(link)"))
            entries.append(AdventureEntryModel(id: UUID(), name: "Nur Link", content: link))
        }

        let report = await model.cleanLinks()

        #expect(report.removed > 0)
        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(!after.entries.contains { $0.content.contains(link) })
        #expect(!after.entries.contains { $0.name == "Nur Link" })
        let old = try #require(after.entries.first { $0.name == "Alt" })
        #expect(old.content.contains("Siehe \(table.name) für Würfe."))
    }

    @Test("The Adventure editor that is open in the review shows the entries Done cleaned, not the ones from before")
    func openEditorFollowsTheCleaner() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let link = try #require(table.link)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        // The review shows the Adventure in the editor of its module: its sheet holds the entries it had when it was built.
        let sheet = try #require(root.editController.editorModel.sheetRootModel)
        sheet.reset(itemId: result.adventureId)
        func sheetTexts() -> [String] {
            sheet.sheetModel.entries.map(\.description)
        }
        #expect(sheetTexts().contains { $0.contains(link) })

        // The Table is renamed in its editor and the Photo-less entry for it stays; then another is removed and Done runs.
        root.tableRoot.editControllable.reset(name: "Neuer Name", description: nil, tags: nil, itemId: tableId, forceSave: true)
        await model.cleanLinks()

        let renamed = LinkBuilder.markdown(name: "Neuer Name", module: .table, itemId: tableId)
        #expect(sheetTexts().contains { $0.contains(renamed) })
        #expect(!sheetTexts().contains { $0.contains(link) })

        model.setRemoved(true, for: table)
        await model.removeMarked()
        await model.cleanLinks()
        #expect(!sheetTexts().contains { $0.contains(tableId.uuidString) })
    }

    @Test("Done leaves no link in the Adventure to a removed Photo, Table, Character, Map or entry, and renamed items get their name")
    func doneFixesLinksOfEveryKind() async throws {
        let root = try await MockRoot.importTestData()
        let content = Self.tableContent(pictures: [
            try Self.photo("Der Turm – Hof", section: 0, bounds: CGRect(x: 40, y: 400, width: 200, height: 150)),
            try Self.photo("Der Turm – Keller", section: 0, bounds: CGRect(x: 40, y: 100, width: 200, height: 150))
        ])
        let result = await root.importAdventure(content)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
        let hall = try #require(model.items.first { $0.kind == .entry && $0.entryId != nil })
        let photos = model.items.filter { $0.kind == .photo }
        #expect(photos.count == 2)

        // A Map and a Character made in the review, from a Photo and from the text of the entry.
        await model.retype(photos[0], to: .map)
        await model.retype(hall, to: .character)
        let map = try #require(model.items.first { $0.kind == .map })
        let character = try #require(model.items.first { $0.kind == .character })
        let table = try #require(model.items.first { $0.kind == .table })
        let keptPhoto = try #require(model.items.first { $0.kind == .photo })
        // One is renamed behind the review's back; the others are removed.
        let keptId = try #require(keptPhoto.itemId)
        root.photoRoot.editControllable.reset(name: "Neuer Keller", description: nil, tags: nil, itemId: keptId, forceSave: true)
        for item in [map, character, table] { model.setRemoved(true, for: item) }

        await model.removeMarked()
        await model.cleanLinks()

        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        for item in [map, character, table] {
            let link = try #require(item.link)
            #expect(!adventure.entries.contains { $0.content.contains(link) })
            let itemId = try #require(item.itemId)
            #expect(!adventure.entries.contains { $0.content.contains(itemId.uuidString) })
        }
        let renamed = LinkBuilder.markdown(name: "Neuer Keller", module: .photo, itemId: keptId)
        #expect(adventure.entries.contains { $0.content.contains(renamed) })
    }

    @Test("The cleaner gives the links of a renamed item its new name")
    func cleanerFollowsRenames() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        // Renamed in the editor of the review, which does not touch the link.
        root.tableRoot.editControllable.reset(name: "Neuer Name", description: nil, tags: nil, itemId: tableId, forceSave: true)
        let report = await model.cleanLinks()

        #expect(report.renamed == 1)
        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        let renamed = LinkBuilder.markdown(name: "Neuer Name", module: .table, itemId: tableId)
        #expect(after.entries.contains { $0.content.contains(renamed) })
        #expect(!after.entries.contains { $0.content.contains("[\(table.name)]") })
    }

    @Test("A Photo made a Map without a link in the Adventure gets a link entry")
    func mapFromUnlinkedPhotoIsLinked() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let controller = AdventurePdfReviewController(root: root)
        let photoId = try #require(root.photoRoot.itemControllable.itemDataModel.items.first)
        var photo = AdventureReviewItem(kind: .photo, itemId: photoId, name: "Turm", page: 1)
        photo.link = nil

        guard case .replaced(let maps) = await controller.retype(photo, to: .map, adventureId: result.adventureId, pdfId: UUID()),
              let map = maps.first, let link = map.link else {
            Issue.record("expected a Map with a link")
            return
        }
        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(after.entries.contains { $0.content == link && $0.name == "Turm" })
    }

    @Test("The inspector takes the place of the page and gives it back; the page button also switches back from the inspector")
    func inspectorSwitchesPage() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        #expect(model.isPageShown && !model.isInspectorShown)
        model.toggleInspector()
        #expect(!model.isPageShown && model.isInspectorShown)
        model.toggleInspector()
        #expect(model.isPageShown && !model.isInspectorShown)

        // The page button leaves the inspector for the page.
        model.toggleInspector()
        model.togglePage()
        #expect(model.isPageShown && !model.isInspectorShown)

        // A page the user hid stays hidden after the inspector.
        model.togglePage()
        #expect(!model.isPageShown)
        model.toggleInspector()
        #expect(model.isInspectorShown)
        model.hideInspector()
        #expect(!model.isPageShown && !model.isInspectorShown)
    }

    @Test("The type control of a row offers the type the item has and the ones it can become; the one that is on does nothing")
    func typeChoices() async throws {
        #expect(AdventurePdfReviewController.choices(of: .photo) == [.photo, .character, .map])
        #expect(AdventurePdfReviewController.choices(of: .map) == [.photo, .map, .text])
        #expect(AdventurePdfReviewController.choices(of: .entry) == [.text, .table, .character, .map])
        for kind in AdventureReviewItem.Kind.allCases {
            #expect(AdventurePdfReviewController.choices(of: kind).contains(AdventurePdfReviewController.type(of: kind)))
        }

        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let link = try #require(table.link)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        #expect(model.type(of: table) == .table)
        await model.choose(.table, for: table)
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) != nil)

        // A choice the row does not offer changes nothing.
        await model.choose(.map, for: table)
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) != nil)

        await model.choose(.text, for: table)
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) == nil)
        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(!after.entries.contains { $0.content.contains(link) })
    }

    @Test("The entry selected in the editor is marked on the page: its own place, else the places of the item")
    func selectedEntryIsMarked() async throws {
        let root = try await MockRoot.importTestData()
        let first = PdfPageArea(page: 1, rect: CGRect(x: 10, y: 10, width: 100, height: 40))
        let second = PdfPageArea(page: 2, rect: CGRect(x: 20, y: 200, width: 100, height: 40))
        let room = PdfPageArea(page: 3, rect: CGRect(x: 30, y: 300, width: 100, height: 40))
        let picture = PdfPageArea(page: 3, rect: CGRect(x: 0, y: 0, width: 400, height: 300))
        let firstEntry = AdventureReviewItem(kind: .entry, entryId: UUID(), name: "Eins", page: 1, areas: [first])
        let secondEntry = AdventureReviewItem(kind: .entry, entryId: UUID(), name: "Zwei", page: 2, areas: [second])
        let roomId = UUID()
        let map = AdventureReviewItem(
            kind: .map, itemId: UUID(), name: "Karte", page: 3, areas: [picture, room], entryAreas: [roomId: [room]]
        )
        let session = AdventurePdfReviewSession(
            adventureId: UUID(), pdfId: UUID(), name: "Der Turm", items: [firstEntry, secondEntry, map]
        )
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        await model.select(firstEntry.id)
        #expect(model.highlightedAreas.isEmpty)

        // An entry of the Adventure with a place of its own on another page: that page is shown.
        await model.selectEntry(secondEntry.entryId)
        #expect(model.shownPage == 2)
        #expect(model.highlightedAreas == [second])

        // The entry of the shown item itself.
        await model.selectEntry(firstEntry.entryId)
        #expect(model.shownPage == 1)
        #expect(model.highlightedAreas == [first])

        // An entry without a place of its own marks the places of the item.
        await model.selectEntry(UUID())
        #expect(model.highlightedAreas == [first])

        await model.selectEntry(nil)
        #expect(model.highlightedAreas.isEmpty)

        // A room of a Map is marked by the section it was read from; the picture stays marked as a place of the item.
        await model.select(map.id)
        await model.selectEntry(roomId)
        #expect(model.highlightedAreas == [room])
        #expect(model.areasOnPage == [picture, room])

        // Another item shows nothing marked.
        await model.select(secondEntry.id)
        #expect(model.highlightedAreas.isEmpty)
    }

    @Test("The text of an entry is added as a new entry of a Table; the entry of the Adventure links to the Table")
    func appendTextToTable() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let entry = try #require(result.items.first { $0.kind == .entry })
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let entryId = try #require(entry.entryId)
        let text = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true)?.entries.first { $0.id == entryId }?.content)
        let before = try #require(root.tableRoot.itemControllable.itemSync(for: tableId)?.entries.count)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        #expect(model.textTargets(for: .table).map(\.id) == [table.id])
        #expect(model.textTargets(for: .map).isEmpty)

        let outcome = AdventurePdfReviewController(root: root).appendText(of: entry, to: table, adventureId: result.adventureId)

        guard case .assigned(let updated) = outcome else {
            Issue.record("Expected the Table to take the entry's place, got \(outcome)")
            return
        }
        #expect(updated.id == table.id)
        #expect(updated.sourceText.contains(text))
        let entries = try #require(root.tableRoot.itemControllable.itemSync(for: tableId)?.entries)
        #expect(entries.count == before + 1)
        #expect(entries.last?.name == entry.name)
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        let link = try #require(updated.link)
        #expect(adventure.entries.first { $0.id == entryId }?.content == link)
    }

    @Test("Discarding the import deletes the Adventure and everything made for it")
    func discardAll() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let tableId = try #require(result.items.first { $0.kind == .table }?.itemId)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        await model.discardAll()

        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) == nil)
        #expect(root.itemController.itemSync(for: result.adventureId, noGame: true) == nil)
        #expect(model.isEmpty)
    }

    @Test("The same Adventure again is not made again, and Discard leaves the library as it was")
    func reimport() async throws {
        let root = try await MockRoot.importTestData()
        var content = Self.tableContent()
        content.reusesExisting = true
        let first = await root.importAdventure(content)
        let tableId = try #require(first.items.first { $0.kind == .table }?.itemId)
        let tables = root.tableRoot.itemControllable.itemDataModel.items.count
        let adventures = root.itemController.itemDataModel.items.count

        let second = await root.importAdventure(content)

        #expect(second.adventureId == first.adventureId)
        #expect(second.items.map(\.kind) == [.table])
        #expect(second.items.first?.itemId == tableId)
        #expect(root.tableRoot.itemControllable.itemDataModel.items.count == tables)
        #expect(root.itemController.itemDataModel.items.count == adventures)

        let session = AdventurePdfReviewSession(
            adventureId: second.adventureId, pdfId: UUID(), name: "Der Turm", items: second.items, reuse: second.reuse
        )
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
        await model.discardAll()

        #expect(root.tableRoot.itemControllable.itemSync(for: tableId) != nil)
        #expect(root.itemController.itemSync(for: first.adventureId, noGame: true) != nil)
    }

    @Test("Deleting an entry removes it from the Adventure")
    func deleteEntry() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let entry = try #require(result.items.first { $0.kind == .entry })

        await AdventurePdfReviewController(root: root).delete(entry, adventureId: result.adventureId, restoresText: false)

        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(!after.entries.contains { $0.id == entry.entryId })
    }

    @Test("A new name and description are saved, and the link of the Adventure follows the name")
    func changeTable() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        let oldLink = try #require(table.link)

        let changed = AdventurePdfReviewController(root: root)
            .change(table, name: " Wilde Tiere ", description: "Was am Turm lauert.", adventureId: result.adventureId)

        #expect(changed.name == "Wilde Tiere")
        let saved = try #require(root.tableRoot.itemControllable.itemSync(for: tableId))
        #expect(saved.name == "Wilde Tiere")
        #expect(saved.description == "Was am Turm lauert.")
        let newLink = LinkBuilder.markdown(name: "Wilde Tiere", module: .table, itemId: tableId)
        #expect(changed.link == newLink)
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(adventure.entries.contains { $0.content.contains(newLink) })
        #expect(!adventure.entries.contains { $0.content.contains(oldLink) })
    }

    /// How a Photo of the import is deleted before Done.
    enum PhotoDeletion: CaseIterable, Sendable {
        /// Switched to Remove in the list.
        case markedRemove
        /// Deleted for good somewhere else (the review does not know).
        case deletedElsewhere
        /// Deleted in its editor: it is in the Trash, where it is still found.
        case trashedInEditor
    }

    @Test("Done leaves no link to a deleted Photo in the entries of the Adventure", arguments: PhotoDeletion.allCases, ["Der Turm – Halle", "Plan (Erdgeschoss) [A]"])
    func doneRemovesLinksToDeletedPhotos(_ deletion: PhotoDeletion, _ photoName: String) async throws {
        let root = try await MockRoot.importTestData()
        let data = try AdventurePdfImportTests.jpegData()
        let content = PdfAdventureContent(
            name: "Der Turm",
            text: AdventureText(
                sections: [AdventureTextSection(title: "Die Halle", content: "Eine große Halle.", firstPage: 1, lastPage: 1)],
                report: AdventurePdfImportTests.report()
            ),
            pictures: [
                AdventurePdfImportTests.picture(photoName, section: 0, use: .adventure, data: data),
                AdventurePdfImportTests.picture("Der Turm – Tor", section: 0, use: .adventure, data: data)
            ]
        )
        let result = await root.importAdventure(content)
        let photos = result.items.filter { $0.kind == .photo }
        try #require(photos.count == 2)
        let removed = photos[0]
        let removedId = try #require(removed.itemId)
        let kept = photos[1]
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
        let before = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(before.entries.contains { $0.content.contains(removedId.uuidString) })
        // In the app the register lists the links of the Adventure (it was filled by an edit, a restart, Validate).
        root.linkControllable.validateLinks(on: result.adventureId)

        switch deletion {
        case .markedRemove: model.setRemoved(true, for: removed)
        case .deletedElsewhere: await root.photoRoot.editControllable.delete(itemId: removedId)
        case .trashedInEditor: root.photoRoot.editControllable.markForDeletion(itemId: removedId, forceSave: true)
        }
        await model.removeMarked()
        await model.cleanLinks()

        if deletion != .trashedInEditor { #expect(root.photoRoot.itemControllable.itemSync(for: removedId) == nil) }
        let after = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(!after.entries.contains { $0.content.localizedStandardContains(removedId.uuidString) })
        // Not even its name is left behind as text where the link was.
        #expect(!after.entries.contains { $0.content.contains(removed.name) }, "left: \(after.entries.map(\.content))")
        #expect(after.entries.contains { $0.content.contains(kept.itemId?.uuidString ?? "-") })
    }

    @Test("A photo becomes a map and back (the photo is the background and stays)")
    func photoAndMap() async throws {
        let root = try await MockRoot.importTestData()
        let data = try AdventurePdfImportTests.jpegData()
        let content = PdfAdventureContent(
            name: "Der Turm",
            text: AdventureText(
                sections: [AdventureTextSection(title: "Die Halle", content: "Eine große Halle.", firstPage: 1, lastPage: 1)],
                report: AdventurePdfImportTests.report()
            ),
            pictures: [AdventurePdfImportTests.picture("Der Turm – Halle", section: 0, use: .adventure, data: data)]
        )
        let result = await root.importAdventure(content)
        let photo = try #require(result.items.first { $0.kind == .photo })
        let photoId = try #require(photo.itemId)
        let photoLink = try #require(photo.link)
        let controller = AdventurePdfReviewController(root: root)

        #expect(AdventurePdfReviewController.retypes(of: .photo) == [.map])

        guard case .replaced(let maps) = await controller.retype(photo, to: .map, adventureId: result.adventureId, pdfId: UUID()),
              let map = maps.first, let mapId = map.itemId else {
            Issue.record("expected a map")
            return
        }
        #expect(map.kind == .map)
        #expect(map.photoId == photoId)
        #expect(root.mapRoot.itemControllable.itemSync(for: mapId)?.name == "Der Turm – Halle")
        var adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        let mapLink = try #require(map.link)
        #expect(adventure.entries.contains { $0.content.contains(mapLink) })
        #expect(!adventure.entries.contains { $0.content.contains(photoLink) })

        guard case .replaced(let photos) = await controller.retype(map, to: .photo, adventureId: result.adventureId, pdfId: UUID()),
              let back = photos.first else {
            Issue.record("expected a photo")
            return
        }
        #expect(back.kind == .photo)
        #expect(back.itemId == photoId)
        #expect(root.mapRoot.itemControllable.itemSync(for: mapId) == nil)
        #expect(root.photoRoot.itemControllable.itemSync(for: photoId) != nil)
        adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(adventure.entries.contains { $0.content.contains(photoLink) })
    }

    @Test("The text of an entry becomes a new Map, Table or Character with its title and one entry of the same title and text", arguments: [AdventurePdfReviewController.Retype.map, .table, .character])
    func entryToNewItem(_ target: AdventurePdfReviewController.Retype) async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let controller = AdventurePdfReviewController(root: root)
        let entry = try #require(result.items.first { $0.kind == .entry && $0.entryId != nil })
        let entryId = try #require(entry.entryId)
        let original = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true)?.entries.first { $0.id == entryId })

        guard case .replaced(let made) = await controller.retype(entry, to: target, adventureId: result.adventureId, pdfId: UUID(), pdfName: "Der Turm"),
              let item = made.first, let itemId = item.itemId, let link = item.link else {
            Issue.record("expected a new item")
            return
        }

        #expect(item.kind == AdventureReviewItem.Kind.allCases.first { AdventurePdfReviewController.type(of: $0) == target })
        // The title is the title of the text; the one entry has the title and the text.
        let model = try #require(
            item.kind == .map ? root.mapRoot.itemControllable.itemSync(for: itemId)
                : item.kind == .table ? root.tableRoot.itemControllable.itemSync(for: itemId)
                : root.characterRoot.itemControllable.itemSync(for: itemId)
        )
        #expect(model.name == original.name)
        // A Map has the cells of its hex grid as entries too: they are no rooms.
        let entries = model.entries.filter { ($0 as? MapEntryModel)?.isHexGrid != true }
        #expect(entries.count == 1)
        #expect(entries.first?.name == original.name)
        #expect(entries.first?.content == original.content)
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(adventure.entries.first { $0.id == entryId }?.content == link)
        #expect(item.sourceText == original.content)
    }

    @Test("A new item the review makes goes into the folder named like the PDF, with the item of its type the import made")
    func newItemIsFiledInFolderOfPdf() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let controller = AdventurePdfReviewController(root: root)
        let entry = try #require(result.items.first { $0.kind == .entry && $0.entryId != nil })
        let table = try #require(result.items.first { $0.kind == .table })
        let tableId = try #require(table.itemId)
        // The import made one Table, which is not in a folder.
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId)?.parentId == nil)

        guard case .replaced(let made) = await controller.retype(
            entry, to: .table, adventureId: result.adventureId, pdfId: UUID(), pdfName: "Der Turm", items: result.items
        ), let newId = made.first?.itemId else {
            Issue.record("expected a new table")
            return
        }
        let folderId = try #require(root.tableRoot.itemControllable.itemSync(for: newId)?.parentId)
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId)?.parentId == folderId)
        #expect(root.tableRoot.itemControllable.itemSync(for: folderId)?.name == "Der Turm")

        // A second new Table joins the same folder.
        guard case .replaced(let again) = await controller.retype(
            entry, to: .table, adventureId: result.adventureId, pdfId: UUID(), pdfName: "Der Turm", items: result.items + made
        ), let secondId = again.first?.itemId else {
            Issue.record("expected a second table")
            return
        }
        #expect(root.tableRoot.itemControllable.itemSync(for: secondId)?.parentId == folderId)
    }

    @Test("A table can be made text of the Adventure again")
    func tableToText() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let controller = AdventurePdfReviewController(root: root)

        let table = try #require(result.items.first { $0.kind == .table })
        #expect(await controller.retype(table, to: .text, adventureId: result.adventureId, pdfId: UUID()) == .removed)
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(adventure.entries.contains { $0.content.contains("Wölfe") })
    }

    @Test("The review model orders the steps, saves the draft when the item is left and drops a deleted item")
    func reviewModel() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })

        // Tables come before the entries of the Adventure.
        #expect(model.steps == [.table, .entry])
        #expect(model.current?.kind == .table)
        #expect(model.canGoBack == false)

        model.draftName = "Tiere"
        await model.goForward()
        #expect(model.current?.kind == .entry)
        let tableId = try #require(result.items.first { $0.kind == .table }?.itemId)
        #expect(root.tableRoot.itemControllable.itemSync(for: tableId)?.name == "Tiere")

        await model.deleteCurrent()
        #expect(model.steps == [.table])
        #expect(model.current?.kind == .table)
    }

    @Test("An item on several pages shows its first page and lets the user see the others, each with its own places")
    func pagesOfAnItem() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(Self.tableContent())
        let item = AdventureReviewItem(
            kind: .entry, name: "Die Halle", page: 2,
            areas: [
                PdfPageArea(page: 2, rect: CGRect(x: 10, y: 10, width: 100, height: 50)),
                PdfPageArea(page: 3, rect: CGRect(x: 20, y: 20, width: 100, height: 50)),
                PdfPageArea(page: 3, rect: CGRect(x: 20, y: 90, width: 100, height: 50))
            ]
        )
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: [item])
        var loaded: [Int] = []
        let model = AdventurePdfReviewModel(
            session: session, controller: AdventurePdfReviewController(root: root),
            loadPage: { page in
                loaded.append(page)
                return nil
            }
        )

        await model.show()
        #expect(model.pages == [2, 3])
        #expect(model.shownPage == 2)
        #expect(model.areasOnPage.count == 1)

        await model.showPage(3)
        #expect(model.shownPage == 3)
        #expect(model.areasOnPage.count == 2)

        // A page the item is not on is not shown.
        await model.showPage(7)
        #expect(model.shownPage == 3)
        #expect(loaded == [2, 3])
    }

    // MARK: - A Photo for a Character or a Map

    private static func photo(_ name: String, section: Int?, bounds: CGRect, page: Int = 3) throws -> AdventurePicture {
        AdventurePicture(
            page: page, name: name, caption: nil, sectionIndex: section, use: .adventure, pixelWidth: 64, pixelHeight: 64,
            data: try AdventurePdfImportTests.jpegData(), bounds: bounds
        )
    }

    @Test("A Photo is given to a Character without a portrait: it is the portrait, its link leaves the Adventure, the Character is described")
    func photoToExistingCharacter() async throws {
        let root = try await MockRoot.importTestData()
        let text = AdventureText(
            sections: [AdventureTextSection(title: "Der Wolf", content: "Ein grauer Wolf lauert.\n\n" + AdventurePdfImportTests.wolfStats, firstPage: 3, lastPage: 3)],
            report: AdventurePdfImportTests.report()
        )
        let content = PdfAdventureContent(
            name: "Der Turm", text: text, pictures: [try Self.photo("Der Turm – Wolf", section: 0, bounds: CGRect(x: 40, y: 400, width: 200, height: 150))]
        )
        let result = await root.importAdventure(content)
        let photo = try #require(result.items.first { $0.kind == .photo })
        let wolf = try #require(result.items.first { $0.kind == .character })
        let photoId = try #require(photo.itemId)
        let wolfId = try #require(wolf.itemId)
        let photoLink = try #require(photo.link)
        #expect(wolf.photoId == nil)
        let controller = AdventurePdfReviewController(root: root)
        #expect(AdventurePdfReviewController.owners(for: .character, in: result.items).map(\.id) == [wolf.id])
        #expect(AdventurePdfReviewController.owners(for: .map, in: result.items).isEmpty)

        let outcome = await controller.assign(
            photo, as: .character, to: .existing(wolf.id), items: result.items, adventureId: result.adventureId, pdfName: "Der Turm",
            language: nil, templateId: nil
        )

        guard case .assigned(let updated) = outcome else {
            Issue.record("expected the Character to take the Photo, got \(outcome)")
            return
        }
        #expect(updated.id == wolf.id)
        #expect(updated.photoId == photoId)
        #expect(updated.areas.contains { $0.rect == CGRect(x: 40, y: 400, width: 200, height: 150) })
        let character = try #require(root.characterRoot.itemControllable.itemSync(for: wolfId) as? ValueModel)
        #expect(character.photoId == photoId)
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(!adventure.entries.contains { $0.content.contains(photoLink) })
        // A Character is given a Photo of a Photo's own kind only.
        let again = await controller.assign(
            photo, as: .character, to: .existing(wolf.id), items: result.items.map { $0.id == updated.id ? updated : $0 }, adventureId: result.adventureId,
            pdfName: "Der Turm", language: nil, templateId: nil
        )
        guard case .failed = again else {
            Issue.record("a Character with a portrait takes no second one, got \(again)")
            return
        }
    }

    @Test("The review of a Map marks the picture and the text of its rooms, on every page they are on")
    func mapMarksPictureAndRooms() async throws {
        let root = try await MockRoot.importTestData()
        let pictureBounds = CGRect(x: 40, y: 300, width: 300, height: 400)
        let firstRoom = CGRect(x: 360, y: 500, width: 200, height: 80)
        let secondRoom = CGRect(x: 40, y: 100, width: 250, height: 90)
        func section(_ title: String, _ content: String, page: Int, bounds: CGRect) -> AdventureTextSection {
            var section = AdventurePdfImportTests.section(title, content, page: page)
            section.regions = [AdventureTextRegion(page: page, bounds: bounds, text: content, isTitle: false)]
            return section
        }
        let text = AdventureText(
            sections: [
                AdventurePdfImportTests.section("ERDGESCHOSS", "Feucht und kalt.", page: 3),
                section("1. Eingangshalle", "Eine hohe Halle.", page: 3, bounds: firstRoom),
                section("2. Wachraum", "Zwei Wachen.", page: 4, bounds: secondRoom)
            ],
            report: AdventurePdfImportTests.report()
        )
        let pictures = [try Self.photo("Turm – Erdgeschoss", section: 1, bounds: pictureBounds)].map { picture in
            var level = picture
            level.use = .map(map: 0)
            return level
        }
        let maps = AdventureMapReader.maps(in: text, classification: text.classified(), pictures: pictures)
        let content = PdfAdventureContent(name: "Turm", text: text, pictures: pictures, maps: PdfMapContent(name: "Turm", maps: maps))

        let result = await root.importAdventure(content)

        let map = try #require(result.items.first { $0.kind == .map })
        #expect(map.areas.contains { $0.page == 3 && $0.rect == pictureBounds })
        #expect(map.areas.contains { $0.page == 3 && $0.rect == firstRoom })
        #expect(map.areas.contains { $0.page == 4 && $0.rect == secondRoom })
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
        await model.go(to: .map)
        #expect(model.pages == [3, 4])
    }

    @Test("A Photo made a new Map leaves the review in the Photos: it goes on with the next Photo, like Keep does")
    func photoToNewMapStaysInPhotos() async throws {
        let root = try await MockRoot.importTestData()
        let text = AdventureText(
            sections: [AdventureTextSection(title: "Der Hof", content: "Ein stiller Hof.", firstPage: 3, lastPage: 3)],
            report: AdventurePdfImportTests.report()
        )
        let content = PdfAdventureContent(
            name: "Der Turm", text: text,
            pictures: [
                try Self.photo("Der Turm – Hof", section: 0, bounds: CGRect(x: 40, y: 400, width: 200, height: 150)),
                try Self.photo("Der Turm – Tor", section: 0, bounds: CGRect(x: 40, y: 100, width: 200, height: 150))
            ]
        )
        let result = await root.importAdventure(content)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
        let photos = result.items.filter { $0.kind == .photo }
        try #require(photos.count == 2)
        #expect(model.current?.id == photos[0].id)

        await model.assignCurrentPhoto(as: .map, to: .new)

        #expect(model.steps.contains(.map))
        #expect(model.current?.id == photos[1].id)
        #expect(model.current?.kind == .photo)
        #expect(model.items.filter { $0.kind == .photo }.count == 1)

        // The last Photo made a Map: no Photo follows, the review goes on with the Maps.
        await model.assignCurrentPhoto(as: .map, to: .new)
        #expect(model.current?.kind == .map)
    }

    @Test("A Photo made a new Map takes the text chosen for it as rooms; the entries of the Adventure keep a link to the Map")
    func photoToNewMapWithRooms() async throws {
        let root = try await MockRoot.importTestData()
        let content = Self.tableContent(pictures: [try Self.photo("Der Turm – Hof", section: 0, bounds: CGRect(x: 40, y: 400, width: 200, height: 150))])
        let result = await root.importAdventure(content)
        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items)
        let model = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
        let entry = try #require(result.items.first { $0.kind == .entry && $0.entryId != nil })
        let entryId = try #require(entry.entryId)
        let text = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true)?.entries.first { $0.id == entryId }?.content)

        // The text of the Adventure is offered, next to the Photo or not.
        let offered = model.roomTexts
        #expect((offered.next + offered.others).contains { $0.id == entry.id })

        await model.assignCurrentPhoto(as: .map, to: .new, rooms: [entry.id])

        let map = try #require(model.items.first { $0.kind == .map })
        let mapId = try #require(map.itemId)
        let rooms = try #require(root.mapRoot.itemControllable.itemSync(for: mapId)?.entries)
        let link = try #require(map.link)
        // The text moved without the link to the Map, which the Photo's link in it had become.
        #expect(rooms.contains { $0.name == entry.name && !$0.content.isEmpty && !$0.content.contains(link) && text.contains($0.content.prefix(20)) })
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        #expect(adventure.entries.first { $0.id == entryId }?.content == link)
    }

    @Test("A Photo made a new Character takes the values of the stat block next to it, and the box holds the link")
    func photoToNewCharacter() async throws {
        let root = try await MockRoot.importTestData()
        let photoBounds = CGRect(x: 40, y: 400, width: 200, height: 150)
        let content = Self.tableContent(pictures: [try Self.photo("Der Turm – Wolf", section: 0, bounds: photoBounds)])
        let result = await root.importAdventure(content)
        let photo = try #require(result.items.first { $0.kind == .photo })
        let photoId = try #require(photo.itemId)
        // The text box next to the picture holds a stat block the reader did not find.
        var box = try #require(result.items.first { $0.kind == .entry && $0.name == "Die Halle" })
        box.areas = [PdfPageArea(page: 3, rect: CGRect(x: 260, y: 420, width: 200, height: 120))]
        let boxEntryId = try #require(box.entryId)
        root.editController.update(itemId: result.adventureId, entryId: boxEntryId, name: "Der Wolf", content: AdventurePdfImportTests.wolfStats, forceSave: true)
        // A far away box is not next to the Photo.
        let far = AdventureReviewItem(
            kind: .entry, name: "Fern", page: 3, areas: [PdfPageArea(page: 3, rect: CGRect(x: 40, y: 10, width: 200, height: 40))]
        )
        let items = [photo, box, far]
        #expect(AdventurePdfReviewController.entriesNext(to: photo, in: items).map(\.id) == [box.id])
        let controller = AdventurePdfReviewController(root: root)

        let outcome = await controller.assign(
            photo, as: .character, to: .new, items: items, adventureId: result.adventureId, pdfName: "Der Turm", language: nil, templateId: nil
        )

        guard case .replaced(let made) = outcome, let item = made.first, let characterId = item.itemId else {
            Issue.record("expected a new Character, got \(outcome)")
            return
        }
        #expect(item.kind == .character)
        #expect(item.photoId == photoId)
        #expect(item.name == "Der Wolf")
        let character = try #require(root.characterRoot.itemControllable.itemSync(for: characterId) as? ValueModel)
        #expect(character.photoId == photoId)
        let values = Dictionary(uniqueKeysWithValues: character.entries.map { ($0.name, $0.value) })
        #expect(values["KÖR"] == "5")
        #expect(values["EP"] == "78")
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        let link = try #require(item.link)
        #expect(adventure.entries.first { $0.id == boxEntryId }?.content == link)
        #expect(!adventure.entries.contains { $0.content.contains(try! #require(photo.link)) })
    }

    @Test("A Photo made a new Character without a stat block next to it is a Character with its name and portrait; a new Map has the Photo as background")
    func photoToNewCharacterAndMapWithoutText() async throws {
        let root = try await MockRoot.importTestData()
        let content = Self.tableContent(pictures: [
            try Self.photo("Der Turm – Wächter", section: 0, bounds: CGRect(x: 40, y: 400, width: 200, height: 150)),
            try Self.photo("Der Turm – Plan", section: 1, bounds: CGRect(x: 40, y: 100, width: 200, height: 150), page: 4)
        ])
        let result = await root.importAdventure(content)
        let guardian = try #require(result.items.first { $0.kind == .photo && $0.name.contains("Wächter") })
        let plan = try #require(result.items.first { $0.kind == .photo && $0.name.contains("Plan") })
        let controller = AdventurePdfReviewController(root: root)

        guard case .replaced(let characters) = await controller.assign(
            guardian, as: .character, to: .new, items: result.items, adventureId: result.adventureId, pdfName: "Der Turm", language: nil, templateId: nil
        ), let character = characters.first, let characterId = character.itemId else {
            Issue.record("expected a Character")
            return
        }
        #expect(character.photoId == guardian.itemId)
        let model = try #require(root.characterRoot.itemControllable.itemSync(for: characterId) as? ValueModel)
        #expect(model.name == "Der Turm – Wächter")
        #expect(model.photoId == guardian.itemId)

        guard case .replaced(let maps) = await controller.assign(
            plan, as: .map, to: .new, items: result.items, adventureId: result.adventureId, pdfName: "Der Turm", language: nil, templateId: nil
        ), let map = maps.first, let mapId = map.itemId else {
            Issue.record("expected a Map")
            return
        }
        #expect(map.kind == .map)
        #expect(map.photoId == plan.itemId)
        #expect((root.mapRoot.itemControllable.itemSync(for: mapId) as? MapModel)?.photoId == plan.itemId)
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        let mapLink = try #require(map.link)
        #expect(adventure.entries.contains { $0.content.contains(mapLink) })
    }
}

#endif
