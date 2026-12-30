// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import AudioRPG
@testable import CoreRPG

/// The download of the files of audio items that are not on this device.
// Serialized: replacing a URL takes the process-wide data-mutation lock, and a parallel one is refused.
@Suite(.serialized)
@MainActor
struct CloudDownloadAudioTests {
    private let module = NetworkModules.audio.token

    /// `apply`, run again while a bulk write of another suite (the iCloud sync tests run in
    /// parallel with this one) holds the process-wide data-mutation lock and refuses it.
    private func apply(
        _ plan: CloudDownloadPlan,
        actions: [UUID: CloudDownloadAction],
        with controller: CloudDownloadController
    ) async -> CloudDownloadController.Outcome {
        var outcome = await controller.apply(plan, actions: actions) { _ in }
        for _ in 0..<20 where outcome == .busy {
            await DataMutationCoordinator.shared.waitUntilIdle()
            outcome = await controller.apply(plan, actions: actions) { _ in }
        }
        return outcome
    }

    private func insertUrlItem(in root: AudioRootModel) throws -> (id: UUID, fileUrl: FileUrl) {
        let id = UUID()
        let address = try #require(URL(string: "https://example.com/clip-\(id.uuidString).mp3"))
        let fileUrl = FileUrl(fileId: id, url: address, location: .url, module: module, relativeUrl: nil)
        root.itemController.replace(model: AudioModel(id: id, name: "Clip \(id.uuidString)", fileUrl: fileUrl), isInsert: true)
        return (id, fileUrl)
    }

    @Test("A URL item is listed whether or not its file is cached, and says which")
    func urlItemIsListedCachedOrNot() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let (id, fileUrl) = try insertUrlItem(in: root)
        let cache = files.remoteCacheURL(for: fileUrl)
        defer { try? FileManager.default.removeItem(at: cache) }
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)

        let before = try #require(await controller.scan())
        #expect(before.urlFiles.map(\.id) == [id])
        #expect(before.urlFiles.first?.isOnDevice == false)
        #expect(before.cloudFiles.isEmpty)

        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: cache)
        let after = try #require(await controller.scan())
        #expect(after.urlFiles.map(\.id) == [id])
        #expect(after.urlFiles.first?.isOnDevice == true)
        #expect(after.uncachedUrlFiles.isEmpty)
    }

    @Test("For a cached URL file Download does nothing, while Replace and Remove Cache have something to do")
    func cachedUrlFilesNeedAnotherAction() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let (id, fileUrl) = try insertUrlItem(in: root)
        let cache = files.remoteCacheURL(for: fileUrl)
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: cache)
        defer { try? FileManager.default.removeItem(at: cache) }
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)
        let model = CloudDownloadModel()

        await model.scan(with: controller)
        guard case .found(let plan) = model.phase else {
            Issue.record("the cached URL item should be listed")
            return
        }
        #expect(plan.urlFiles.map(\.id) == [id])
        #expect(model.action(for: id) == .download)
        #expect(model.hasSelection == false)
        #expect(model.replacesUrls == false)
        model.setAction(.removeCache, for: id)
        #expect(model.hasSelection)
        #expect(model.replacesUrls == false)
        model.setAction(.replace, for: id)
        #expect(model.hasSelection)
        #expect(model.replacesUrls, "replacing is what needs the confirmation")
        model.setAllUrlActions(.download)
        #expect(model.hasSelection == false)
    }

    @Test("An uncached URL file can be downloaded, and has no cache to remove")
    func uncachedUrlFileActions() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let (id, _) = try insertUrlItem(in: root)
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)
        let model = CloudDownloadModel()

        await model.scan(with: controller)
        #expect(model.hasSelection, "Download is the default action and has a file to get")
        model.setAction(.removeCache, for: id)
        #expect(model.hasSelection == false)
    }

    @Test("Replacing a URL stores the file in the iCloud folder, points the item at it and drops the cache")
    func replacesUrlWithCloudFile() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let (id, fileUrl) = try insertUrlItem(in: root)
        let cache = files.remoteCacheURL(for: fileUrl)
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: cache)
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)
        let plan = CloudDownloadPlan(urlFiles: [.init(id: id, name: "Clip", detail: fileUrl.rawUrl.absoluteString)])

        let outcome = await apply(plan, actions: [id: .replace], with: controller)

        #expect(outcome == .finished(CloudDownloadSummary(replaced: 1)))
        let stored = try #require(root.itemController.itemSync(for: id, noGame: true)?.fileUrl)
        defer { files.delete(stored) }
        #expect(stored.location == .newCloud)
        #expect(stored.rawUrl.pathExtension == "mp3")
        let diskUrl = try #require(files.cloudDocumentController.fullUrl(fileUrl: stored.rawUrl))
        #expect(try Data(contentsOf: diskUrl) == Data("sound".utf8))
        #expect(!FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)))
    }

    @Test("Download leaves a cached file and the item's URL as they are")
    func downloadKeepsTheCachedFileAndUrl() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let (id, fileUrl) = try insertUrlItem(in: root)
        let cache = files.remoteCacheURL(for: fileUrl)
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: cache)
        defer { try? FileManager.default.removeItem(at: cache) }
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)
        let plan = CloudDownloadPlan(urlFiles: [.init(id: id, name: "Clip", detail: fileUrl.rawUrl.absoluteString)])

        let outcome = await apply(plan, actions: [id: .download], with: controller)

        // The file is cached already, so nothing is fetched: it is skipped.
        #expect(outcome == .finished(CloudDownloadSummary(skipped: 1)))
        #expect(FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)))
        #expect(root.itemController.itemSync(for: id, noGame: true)?.fileUrl?.location == .url)
    }

    @Test("Remove Cache deletes the cached copy and keeps the item's URL")
    func removeCacheKeepsTheUrl() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let (id, fileUrl) = try insertUrlItem(in: root)
        let cache = files.remoteCacheURL(for: fileUrl)
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: cache)
        defer { try? FileManager.default.removeItem(at: cache) }
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)
        let plan = CloudDownloadPlan(urlFiles: [.init(id: id, name: "Clip", detail: fileUrl.rawUrl.absoluteString, isOnDevice: true)])

        let outcome = await apply(plan, actions: [id: .removeCache], with: controller)

        #expect(outcome == .finished(CloudDownloadSummary(cacheRemoved: 1)))
        #expect(!FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)))
        #expect(root.itemController.itemSync(for: id, noGame: true)?.fileUrl == fileUrl)
    }

    @Test("A download that fails names the item and leaves its URL")
    func failedDownloadIsReported() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let id = UUID()
        // Nothing listens on port 1: the request is refused at once, without leaving the device.
        let address = try #require(URL(string: "https://localhost:1/clip-\(id.uuidString).mp3"))
        let fileUrl = FileUrl(fileId: id, url: address, location: .url, module: module, relativeUrl: nil)
        root.itemController.replace(model: AudioModel(id: id, name: "Unreachable", fileUrl: fileUrl), isInsert: true)
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)
        let plan = CloudDownloadPlan(urlFiles: [.init(id: id, name: "Unreachable", detail: address.absoluteString)])

        let outcome = await apply(plan, actions: [id: .download], with: controller)

        #expect(outcome == .finished(CloudDownloadSummary(failed: ["Unreachable"])))
        #expect(root.itemController.itemSync(for: id, noGame: true)?.fileUrl == fileUrl)
    }

    @Test("An item that gets another file while its copy is made keeps it; the copy is removed")
    func itemChangedWhileCopying() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let (id, fileUrl) = try insertUrlItem(in: root)
        let cache = files.remoteCacheURL(for: fileUrl)
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sound".utf8).write(to: cache)
        defer { try? FileManager.default.removeItem(at: cache) }
        let other = FileUrl(
            fileId: id, url: try #require(URL(string: "https://example.com/other-\(id.uuidString).mp3")), location: .url, module: module, relativeUrl: nil
        )
        let name = "Clip \(id.uuidString)"
        let copy = try #require(URL(string: "/")).appending(component: "\(name).mp3")

        var copyExisted = false
        let replaced = try await root.editController.replaceRemoteFileWithCloudFile(itemId: id, forceSave: true) {
            copyExisted = files.cloudDocumentController.fullUrl(fileUrl: copy)
                .map { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } ?? false
            root.itemController.replace(model: AudioModel(id: id, name: name, fileUrl: other), isInsert: false)
        }

        #expect(!replaced)
        #expect(copyExisted, "the copy had been made")
        let diskUrl = try #require(files.cloudDocumentController.fullUrl(fileUrl: copy))
        #expect(await awaitCondition { !FileManager.default.fileExists(atPath: diskUrl.path(percentEncoded: false)) })
        #expect(root.itemController.itemSync(for: id, noGame: true)?.fileUrl == other)
        #expect(FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)), "the cached file stays")
    }

    @Test("Each item gets its own action")
    func actionsAreChosenPerItem() async throws {
        let root = AudioRootModel.testRoot()
        await root.itemController.resetData()
        let files = try #require(root.itemController.fileUrlDataController)
        let kept = try insertUrlItem(in: root)
        let removed = try insertUrlItem(in: root)
        var caches: [URL] = []
        for item in [kept, removed] {
            let cache = files.remoteCacheURL(for: item.fileUrl)
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("sound".utf8).write(to: cache)
            caches.append(cache)
        }
        defer { caches.forEach { try? FileManager.default.removeItem(at: $0) } }
        let controller = CloudDownloadController(itemController: root.itemController, editController: root.editController)
        let plan = CloudDownloadPlan(urlFiles: [
            .init(id: kept.id, name: "Kept", detail: kept.fileUrl.rawUrl.absoluteString, isOnDevice: true),
            .init(id: removed.id, name: "Removed", detail: removed.fileUrl.rawUrl.absoluteString, isOnDevice: true)
        ])

        let outcome = await apply(plan, actions: [kept.id: .download, removed.id: .removeCache], with: controller)

        #expect(outcome == .finished(CloudDownloadSummary(cacheRemoved: 1, skipped: 1)))
        #expect(FileManager.default.fileExists(atPath: caches[0].path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: caches[1].path(percentEncoded: false)))
    }
}
#endif
