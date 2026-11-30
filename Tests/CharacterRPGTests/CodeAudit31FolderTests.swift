// @copyright André Trettin

#if canImport(Testing)
@testable import CharacterRPG
@testable import CoreRPG
import Foundation
import Testing

/// CODE_AUDIT_31 §5.44: folder list and selection on a real module root.
@MainActor
@Suite("Code audit 31: folder list")
struct CodeAudit31FolderTests {
    @Test("The context menu delete keeps the editor until the delete is confirmed")
    func contextDeleteKeepsEditorUntilConfirmed() async throws {
        let root = try await MockRoot.importTestData()
        let itemId = await root.itemController.addNew(type: .item)
        let listModel = root.folderListController.listModel
        listModel.list = [FolderListItemModel(id: itemId, source: ItemRowModel(itemId: itemId, typeId: root.itemController.config.module), level: 0, isShown: false)]
        root.editController.editorModel.setCurrentItemId(itemId)
        let menu = ContextMenuMultiController(editController: root.editController, itemController: root.itemController, listModel: listModel)

        let removing = menu.deleteItem(currentSelected: itemId)
        #expect(root.editController.editorModel.currentItemId == itemId)

        root.editController.confirmRemoval(of: removing, keeping: [], forceSave: false)
        #expect(root.editController.editorModel.currentItemId == nil)
    }
}
#endif
