// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import CoreRPG
@testable import PhotoRPG

/// §5.44: the scoped inspector list of a collection (album).
@MainActor
@Suite("Code audit 31: PhotoRPG folder list")
struct CodeAudit31PhotoFolderTests {
    @Test("The scoped inspector lists an album's members in entry order")
    func albumMembersKeepEntryOrder() async {
        let root = PhotoRootModel.testRoot()
        await root.itemController.resetData()
        let edit = root.editController
        let albumId = await root.itemController.addNew(type: .collection)
        let zetaId = await root.itemController.addNew(type: .item)
        edit.reset(name: "Zeta", itemId: zetaId, forceSave: false)
        let alphaId = await root.itemController.addNew(type: .item)
        edit.reset(name: "Alpha", itemId: alphaId, forceSave: false)
        edit.addItem(itemId: zetaId, parentId: albumId)
        edit.addItem(itemId: alphaId, parentId: albumId)

        let results = await root.searchController.inspectorSearchResults(
            searchText: "", listMode: .list, displayMode: .medium, focusId: albumId
        )

        #expect(results.map(\.itemName) == ["Zeta", "Alpha"])
    }
}

@MainActor
@Suite("Code audit 31: PhotoRPG bugs")
struct CodeAudit31PhotoBugTests {
    /// §5.38: showing the same photo twice must be observable, or a closed viewer stays closed.
    @Test("Presenting the same photo again changes the observable presentation count")
    func samePhotoPresentedAgainIsObservable() {
        let model = PhotoGamePresentationModel()
        let photoId = UUID()

        model.present(itemId: photoId)
        let first = model.presentationCount
        model.present(itemId: photoId)

        #expect(model.presentationCount != first)
        #expect(model.presentedItemId == photoId)
    }
}
#endif
