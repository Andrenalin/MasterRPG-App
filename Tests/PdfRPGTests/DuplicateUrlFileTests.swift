// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import CoreRPG
@testable import PdfRPG

/// Duplicating an item that links a remote file: the copy links the same address. It does not get
/// a file of its own in the iCloud folder, which would turn the link into a stored file.
@Suite(.serialized)
@MainActor
struct DuplicateUrlFileTests {
    private let module = NetworkModules.pdf.token

    private func storedFiles(_ files: FileUrlDataController) async -> [[String]] {
        await CloudFolderScan.listing(below: files.cloudDocumentController.moduleUrl, fileTypes: files.fileTypes)?.files.map(\.components) ?? []
    }

    @Test("A duplicated PDF with a URL file links the same URL and gets no file in the cloud folder")
    func duplicateKeepsTheUrl() async throws {
        let root = PdfRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let originalId = UUID()
        let address = try #require(URL(string: "https://example.com/rules/\(originalId.uuidString).pdf"))
        let originalFileUrl = FileUrl(fileId: originalId, url: address, location: .url, module: module, relativeUrl: nil)
        root.itemController.replace(model: PdfModel(id: originalId, name: "Core Rules", fileUrl: originalFileUrl), isInsert: true)
        // The remote file is cached, so a copy that reads the file would find it and store it.
        let cache = files.remoteCacheURL(for: originalFileUrl)
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("%PDF-1.4".utf8).write(to: cache)
        defer { try? FileManager.default.removeItem(at: cache) }
        let storedBefore = await storedFiles(files)

        await root.editController.duplicate(item: try #require(root.itemController.itemSync(for: originalId)))

        let copyIds = root.itemController.itemDataModel.items.filter { $0 != originalId }
        let copyId = try #require(copyIds.first)
        #expect(copyIds.count == 1)
        let copy = try #require(root.itemController.itemSync(for: copyId, noGame: true))
        let copyFileUrl = try #require(copy.fileUrl, "the copy keeps a file reference")
        #expect(copyFileUrl.location == .url)
        #expect(copyFileUrl.rawUrl == address)
        #expect(copyFileUrl.fileId == copyId, "the reference belongs to the copy")
        #expect(copyFileUrl.module == module)
        #expect(await storedFiles(files) == storedBefore, "no file was written to the cloud folder")

        let original = try #require(root.itemController.itemSync(for: originalId, noGame: true))
        #expect(original.fileUrl == originalFileUrl, "the original is unchanged")
    }
}
#endif
