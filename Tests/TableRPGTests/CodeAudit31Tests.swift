// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import TableRPG

/// CODE_AUDIT_31 §5.53: an entry's update refreshed only the linked sheets it had.
@MainActor
@Suite("Code audit 31: Table sheet links", .serialized)
struct CodeAudit31TableSheetTests {
    @Test("A link added to an entry's text shows its sheet after the update")
    func addedLinkShowsItsSheet() async throws {
        let root = try await MockRoot.importTestData()
        let linkedId = UUID()
        let tableId = UUID()
        let entryId = UUID()
        root.editController.save(updated: TableModel(id: linkedId, name: "Treasure", entries: [TableEntryModel(id: UUID(), name: "Gold", content: "")]), message: "Create", forceSave: false)
        root.editController.save(updated: TableModel(id: tableId, name: "Loot", entries: [TableEntryModel(id: entryId, name: "Roll", content: "Nothing")]), message: "Create", forceSave: false)
        let rootManager = RootManager(diceRoot: root.diceRoot, generatorRoot: root, pdfRoot: root.pdfRoot, tableRoot: root)
        let sut = SheetController(itemController: root.itemController)
        let sheet = sut.sheet(root: rootManager, itemId: tableId, destination: nil, level: 0, isShown: true, isEditor: false)
        let entrySheet = try #require(sheet.entries.first { $0.source.entryId == entryId })
        #expect(entrySheet.entries.isEmpty)

        let link = LinkBuilder.markdown(name: "Treasure", module: .table, itemId: linkedId)
        root.editController.save(updated: TableModel(id: tableId, name: "Loot", entries: [TableEntryModel(id: entryId, name: "Roll", content: "See \(link)")]), message: "Edit", forceSave: false)
        sut.update(root: rootManager, sheetModel: sheet, isEditor: false)

        let updated = try #require(sheet.entries.first { $0.source.entryId == entryId })
        #expect(updated.entries.map(\.source.itemId) == [linkedId])
    }
}

/// CODE_AUDIT_31 §5.53: the shared helper keeps the open sheets when the links are the same.
@MainActor
@Suite("Code audit 31: linked sheet adoption")
struct CodeAudit31LinkedSheetTests {
    @Test("Same links keep the sheets, changed links take the new ones")
    func adoptsOnlyChangedLinks() {
        let linked = SheetModel(source: ItemRowModel(itemId: UUID(), typeId: .dice), name: "", description: "", entries: [])
        let sheet = SheetModel(source: ItemRowModel(itemId: UUID(), typeId: .table), name: "", description: "", entries: [linked])
        let same = SheetModel(source: sheet.source, name: "", description: "", entries: [SheetModel(source: linked.source, name: "", description: "", entries: [])])

        #expect(!sheet.adoptLinkedSheets(of: same))
        #expect(sheet.entries.first === linked)
        #expect(sheet.adoptLinkedSheets(of: SheetModel(source: sheet.source, name: "", description: "", entries: [])))
        #expect(sheet.entries.isEmpty)
    }
}
#endif
