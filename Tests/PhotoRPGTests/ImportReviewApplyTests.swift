// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import CoreRPG
@testable import PhotoRPG

/// CODE_AUDIT_26 §10.2: the import review apply pipeline, away from its view.
@Suite(.serialized)
@MainActor
struct ImportReviewApplyTests {
    private func folderWithChildren() async -> (root: PhotoRootModel, folderId: UUID, keptId: UUID, deletedId: UUID) {
        let root = PhotoRootModel.testRoot()
        await root.itemController.resetData()
        let folderId = await root.itemController.addNew(type: .folder)
        let keptId = await root.itemController.addNew(type: .item)
        let deletedId = await root.itemController.addNew(type: .item)
        root.editController.reset(name: "Folder", itemId: folderId, forceSave: false)
        root.editController.reset(name: "Kept", itemId: keptId, forceSave: false)
        root.editController.reset(name: "Deleted", itemId: deletedId, forceSave: false)
        root.editController.addItem(itemId: keptId, parentId: folderId)
        root.editController.addItem(itemId: deletedId, parentId: folderId)
        return (root, folderId, keptId, deletedId)
    }

    /// A library photo and the review of an import of it, with `change` made to the imported copy.
    private func review(of root: PhotoRootModel, _ change: (PhotoModel) -> Void) async throws -> (id: UUID, item: ImportReviewItemModel) {
        let id = await root.itemController.addNew(type: .item)
        root.editController.reset(name: "Old", itemId: id, forceSave: false)
        let existing = try #require(root.itemController.itemSync(for: id, noGame: true)).copy()
        let imported = existing.copy()
        change(imported)
        let merged = existing.copy()
        let single = SingleItemImportModel.from(item: SingleReviewItem(existing: existing, imported: imported, merged: merged))
        return (id, ImportReviewItemModel(id: id, kind: .different, itemModel: single))
    }

    private func libraryItem(_ id: UUID, in root: PhotoRootModel) throws -> PhotoModel {
        try #require(root.itemController.itemSync(for: id, noGame: true))
    }

    @Test("Taking the imported version applies it, keeping the existing one changes nothing")
    func appliedAndRejected() async throws {
        let root = PhotoRootModel.testRoot()
        await root.itemController.resetData()
        let applied = try await review(of: root) { $0.name = "New" }
        applied.item.itemModel.applyItemDecision(.imported)
        let rejected = try await review(of: root) { $0.name = "New" }
        rejected.item.itemModel.applyItemDecision(.existing)

        let appliedOutcome = await ImportReviewApplyController.apply(item: applied.item, root: root)
        let rejectedOutcome = await ImportReviewApplyController.apply(item: rejected.item, root: root)

        #expect(appliedOutcome == .applied)
        #expect(try libraryItem(applied.id, in: root).name == "New")
        #expect(rejectedOutcome == .unchanged)
        #expect(try libraryItem(rejected.id, in: root).name == "Old")
    }

    @Test("A change made to the item while the review was open is kept")
    func changeDuringReviewIsMerged() async throws {
        let root = PhotoRootModel.testRoot()
        await root.itemController.resetData()
        let change = try await review(of: root) { $0.name = "New" }
        change.item.itemModel.applyItemDecision(.imported)
        root.editController.reset(description: "Written meanwhile", itemId: change.id, forceSave: false)

        let outcome = await ImportReviewApplyController.apply(item: change.item, root: root)

        #expect(outcome == .applied)
        let item = try libraryItem(change.id, in: root)
        #expect(item.name == "New")
        #expect(item.description == "Written meanwhile")
    }

    @Test("Taking the imported version of a trashed item restores it")
    func trashedItemIsRestored() async throws {
        let root = PhotoRootModel.testRoot()
        await root.itemController.resetData()
        let id = await root.itemController.addNew(type: .item)
        root.editController.reset(name: "Old", itemId: id, forceSave: false)
        let imported = try libraryItem(id, in: root).copy()
        root.editController.markForDeletion(itemId: id, forceSave: false)
        let trashed = try libraryItem(id, in: root).copy()
        try #require(trashed.displayState == DisplayStateMask.totalHidden.rawValue)
        let single = SingleItemImportModel.from(item: SingleReviewItem(existing: trashed, imported: imported, merged: imported.copy()))
        single.applyItemDecision(.imported)

        let outcome = await ImportReviewApplyController.apply(item: ImportReviewItemModel(id: id, kind: .different, itemModel: single), root: root)

        #expect(outcome == .applied)
        #expect(try libraryItem(id, in: root).displayState != DisplayStateMask.totalHidden.rawValue)
    }

    @Test("Settling a review keeps a replaced file another item uses, and removes it once none does")
    func sharedPreviousFileSurvives() async throws {
        let root = PhotoRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let folder = files.cloudDocumentController.moduleUrl.appending(path: "Settle-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func storedFile(_ name: String) throws -> FileUrl {
            let url = folder.appending(path: name)
            try Data(name.utf8).write(to: url)
            return FileUrl(fileId: UUID(), url: url, location: .newCloud, module: NetworkModules.photo.token, relativeUrl: nil)
        }
        func addPhoto(with fileUrl: FileUrl) async throws -> UUID {
            let id = await root.itemController.addNew(type: .item)
            let model = try libraryItem(id, in: root).copy()
            model.fileUrl = fileUrl
            root.itemController.replace(model: model, isInsert: false)
            return id
        }
        let previous = try storedFile("Previous.png")
        let written = try storedFile("Written.png")
        let replaced = try await addPhoto(with: written)
        let other = try await addPhoto(with: previous)
        let previousPath = try #require(files.storedLocation(of: previous)).path
        try #require(FileManager.default.fileExists(atPath: previousPath))
        let write = ImportedFileWrite(written: written, previous: previous)

        await root.itemController.settleImportedFile(write, itemId: replaced)
        #expect(FileManager.default.fileExists(atPath: previousPath))

        root.editController.markForDeletion(itemId: other, forceSave: false)
        await root.editController.delete(itemId: other)
        // Deleting the item may already have taken the file; write it again, so that the settle is what removes it.
        try Data("again".utf8).write(to: folder.appending(path: "Previous.png"))
        await root.itemController.settleImportedFile(write, itemId: replaced)

        #expect(!FileManager.default.fileExists(atPath: previousPath))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Written.png").path))
    }

    @Test("A reviewed deletion goes to the trash, not away")
    func deletionIsTrashed() async throws {
        let (root, folderId, keptId, _) = await folderWithChildren()

        await ImportReviewApplyController.finishReview(root: root, appliedIds: [], deletedIds: [keptId])

        let item = try #require(root.itemController.itemSync(for: keptId, noGame: true))
        #expect(item.displayState == DisplayStateMask.totalHidden.rawValue)
        #expect(root.itemController.itemSync(for: folderId, noGame: true) != nil)
    }

    @Test("The children of a deleted folder that stay move to root; the deleted one stays in the trash")
    func keptChildrenOfDeletedFolderMoveToRoot() async throws {
        let (root, folderId, keptId, deletedId) = await folderWithChildren()

        await ImportReviewApplyController.finishReview(root: root, appliedIds: [], deletedIds: [folderId, deletedId])

        let folder = try #require(root.itemController.itemSync(for: folderId, noGame: true))
        #expect(folder.displayState == DisplayStateMask.totalHidden.rawValue)
        let kept = try #require(root.itemController.itemSync(for: keptId, noGame: true))
        #expect(kept.parentId == nil, "the child that stays is not left under the trashed folder")
        #expect(kept.displayState != DisplayStateMask.totalHidden.rawValue)
        let deleted = try #require(root.itemController.itemSync(for: deletedId, noGame: true))
        #expect(deleted.displayState == DisplayStateMask.totalHidden.rawValue)
    }

    @Test("Nothing applied and nothing deleted changes nothing")
    func emptyReviewIsANoOp() async throws {
        let (root, folderId, keptId, deletedId) = await folderWithChildren()

        await ImportReviewApplyController.finishReview(root: root, appliedIds: [], deletedIds: [])

        for id in [keptId, deletedId] {
            let item = try #require(root.itemController.itemSync(for: id, noGame: true))
            #expect(item.parentId == folderId)
            #expect(item.displayState != DisplayStateMask.totalHidden.rawValue)
        }
        let folder = try #require(root.itemController.itemSync(for: folderId, noGame: true))
        #expect(folder.entries.count == 2)
        #expect(Set(folder.entries.map(\.childId)) == [keptId, deletedId])
    }

    @Test("Settling review files forgets the writes of a review, also without a root manager")
    func settleClearsTheWrites() async {
        let importModel = ItemDataImportModel()
        let fileUrl = FileUrl(fileId: UUID(), url: URL(filePath: "/review/file.jpg"), location: .local, module: "PhotoRPGTests", relativeUrl: nil)
        importModel.reviewFileWrites = [(module: .photo, itemId: UUID(), write: ImportedFileWrite(written: fileUrl, previous: nil))]

        await ImportReviewApplyController.settleReviewFiles(importModel: importModel, rootManager: nil)

        #expect(importModel.reviewFileWrites.isEmpty)
    }
}
#endif
