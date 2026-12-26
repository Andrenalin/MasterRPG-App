// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG
@testable import PhotoRPG

/// Commits over items the library already has, with binaries. An extension of `ExternalImportTests`, whose
/// `.serialized` covers these too: `commit` takes a process-wide lock.
extension ExternalImportTests {
    private struct Failure: Error {}

    private static let provenance = ExternalImportProvenance(source: "Test")

    private func photoItem(_ id: UUID, name: String, attachment: ExternalImportAttachment? = nil) -> ExternalImportBatchItem {
        ExternalImportBatchItem(
            id: id, module: .photo, name: name, model: PhotoModel(id: id, name: name, category: .entry),
            provenance: Self.provenance, attachment: attachment
        )
    }

    private func attachment(_ content: String, fileId: UUID = UUID()) -> ExternalImportAttachment {
        ExternalImportAttachment(fileId: fileId, suggestedFilename: "picture.png", data: Data(content.utf8))
    }

    /// A commit that replaces the items; `save` is what persisting them does.
    @discardableResult
    private func commit(
        _ items: [ExternalImportBatchItem], into root: PhotoRootModel, save: @escaping @Sendable () async throws -> Void = {}
    ) async throws -> ExternalImportResult {
        let session = ExternalImportReviewSession(
            batch: ExternalImportBatch(title: "Overwrite", provenance: Self.provenance, items: items),
            defaultDecision: .replace
        )
        return try await session.commit(rootManager: RootManager(anyRoot: root), consolidatedSave: save)
    }

    private func photo(_ id: UUID, in root: PhotoRootModel) throws -> PhotoModel {
        try #require(root.itemController.itemSync(for: id, noGame: true))
    }

    private func storedPath(of id: UUID, in root: PhotoRootModel) throws -> String {
        let files = try #require(root.itemController.fileUrlDataController)
        let fileUrl = try #require(try photo(id, in: root).fileUrl)
        return try #require(files.storedLocation(of: fileUrl)).path
    }

    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    /// Whether the photo folder holds a file the import named after `fileId`.
    private func holdsFile(_ fileId: UUID, in root: PhotoRootModel) throws -> Bool {
        let files = try #require(root.itemController.fileUrlDataController)
        let folder = files.cloudDocumentController.moduleUrl
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.contains { $0.hasPrefix(fileId.uuidString) }
    }

    @Test("A failed save brings back the replaced item and its file, and removes the new one")
    func failedReplaceRestores() async throws {
        let root = PhotoRootModel.testRoot()
        let id = UUID()
        try await commit([photoItem(id, name: "Old", attachment: attachment("old \(id)"))], into: root)
        let oldPath = try storedPath(of: id, in: root)
        defer { try? FileManager.default.removeItem(atPath: oldPath) }
        let oldFileUrl = try photo(id, in: root).fileUrl
        let newFileId = UUID()
        let saves = OverwriteSaveCount()

        await #expect(throws: Failure.self) {
            try await commit([photoItem(id, name: "New", attachment: attachment("new \(id)", fileId: newFileId))], into: root) {
                // Only the commit's save fails, not the one of the restored item.
                if await saves.next() == 1 { throw Failure() }
            }
        }

        #expect(try photo(id, in: root).name == "Old")
        #expect(try photo(id, in: root).fileUrl == oldFileUrl)
        #expect(exists(oldPath))
        #expect(try !holdsFile(newFileId, in: root))
    }

    @Test("A replaced file goes away, unless another item uses it")
    func sharedSupersededFileSurvives() async throws {
        let root = PhotoRootModel.testRoot()
        let id = UUID()
        let otherId = UUID()
        try await commit([photoItem(id, name: "First", attachment: attachment("shared \(id)"))], into: root)
        let other = PhotoModel(id: otherId, name: "Second", category: .entry)
        other.fileUrl = try photo(id, in: root).fileUrl
        root.itemController.replace(model: other, isInsert: true, forceSave: true)
        let sharedPath = try storedPath(of: id, in: root)

        try await commit([photoItem(id, name: "First", attachment: attachment("first \(id)"))], into: root)
        let firstPath = try storedPath(of: id, in: root)
        defer { try? FileManager.default.removeItem(atPath: firstPath) }
        #expect(firstPath != sharedPath)
        #expect(exists(sharedPath), "the other item still shows it")

        try await commit([photoItem(otherId, name: "Second", attachment: attachment("second \(id)"))], into: root)
        let secondPath = try storedPath(of: otherId, in: root)
        defer { try? FileManager.default.removeItem(atPath: secondPath) }
        #expect(!exists(sharedPath), "nothing shows it any more")
    }

    @Test("An attachment of another size or content than announced is not installed", arguments: [true, false])
    func wrongAttachmentIsRejected(wrongSize: Bool) async throws {
        let root = PhotoRootModel.testRoot()
        let id = UUID()
        try await commit([photoItem(id, name: "Old")], into: root)
        let data = Data("data \(id)".utf8)
        let fileId = UUID()
        let bad = ExternalImportAttachment(
            fileId: fileId,
            suggestedFilename: "picture.png",
            expectedByteCount: wrongSize ? data.count + 1 : data.count,
            contentHash: FileUrl.contentHash(of: wrongSize ? data : Data("other".utf8)),
            load: { data }
        )

        do {
            try await commit([photoItem(id, name: "New", attachment: bad)], into: root)
            Issue.record("Expected the attachment to be rejected")
        } catch let error as ExternalImportError {
            switch error {
            case .attachmentSizeMismatch where wrongSize, .attachmentHashMismatch where !wrongSize: break
            default: Issue.record("Unexpected error \(error)")
            }
        }

        #expect(try photo(id, in: root).name == "Old")
        #expect(try photo(id, in: root).fileUrl == nil)
        #expect(try !holdsFile(fileId, in: root))
    }

    @Test("An item changed while its attachment loads stops the commit and keeps the change")
    func itemChangedDuringLoad() async throws {
        let root = PhotoRootModel.testRoot()
        let id = UUID()
        try await commit([photoItem(id, name: "Old")], into: root)
        let fileId = UUID()
        let data = Data("late \(id)".utf8)
        let slow = ExternalImportAttachment(fileId: fileId, suggestedFilename: "picture.png") {
            await MainActor.run { root.editController.reset(description: "Written meanwhile", itemId: id, forceSave: true) }
            return data
        }

        do {
            try await commit([photoItem(id, name: "New", attachment: slow)], into: root)
            Issue.record("Expected the commit to stop")
        } catch let error as ExternalImportError {
            guard case .itemChangedDuringImport = error else {
                Issue.record("Unexpected error \(error)")
                return
            }
        }

        #expect(try photo(id, in: root).name == "Old")
        #expect(try photo(id, in: root).description == "Written meanwhile")
        #expect(try !holdsFile(fileId, in: root))
    }

    @Test("Cancelling after the first item takes it back")
    func cancelAfterFirstItem() async throws {
        let root = PhotoRootModel.testRoot()
        // Items are committed in the order of their ids.
        let firstId = try #require(UUID(uuidString: "00000000-" + UUID().uuidString.dropFirst(9)))
        let secondId = try #require(UUID(uuidString: "FFFFFFFF-" + UUID().uuidString.dropFirst(9)))
        let data = Data("cancel \(secondId)".utf8)
        let cancelling = ExternalImportAttachment(suggestedFilename: "picture.png") {
            withUnsafeCurrentTask { $0?.cancel() }
            return data
        }

        let task = Task {
            try await commit([photoItem(firstId, name: "First"), photoItem(secondId, name: "Second", attachment: cancelling)], into: root)
        }

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(root.itemController.itemSync(for: firstId, noGame: true) == nil)
        #expect(root.itemController.itemSync(for: secondId, noGame: true) == nil)
    }
}

private actor OverwriteSaveCount {
    private var value = 0

    func next() -> Int {
        value += 1
        return value
    }
}
