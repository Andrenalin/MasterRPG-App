// @copyright André Trettin

import Foundation
import os.log
import Synchronization

actor FileBookmarkModel {
    /// - Parameter seedName: A store whose bookmarks this one starts with, as long as it was
    ///   never written itself. The seed is only read.
    init(name: String, priority: TaskPriority, seedName: String? = nil) {
        let itemController = FileDataController<Bookmarks>(name: name)
        self.itemController = itemController
        seedController = seedName.map { FileDataController<Bookmarks>(name: $0) }
        fetchTask = Task(priority: priority) {
            await itemController.fetch()
        }
    }

    static let deviceId = UUID(uuidString: "F4AC90DF-36F2-4151-B283-F0CF9D0BAC33")!
    static let folderId = UUID(uuidString: "8393e8f6-f6d2-11ed-b67e-0242ac120002")!

    private var fileBookmarks: [UUID: Data] = [:]
    private var folderBookmarks: [UUID: Data] = [:]
    private var didFetch = false

    private struct Bookmarks: Codable, Storable, Sendable {
        let id: UUID
        let bookmarks: [UUID: Data]
    }
    private let itemController: FileDataController<Bookmarks>
    private let seedController: FileDataController<Bookmarks>?
    private let fetchTask: Task<Bool, Never>
    /// Changes made while the stored file could not be read. They are merged into the stored
    /// bookmarks once a read succeeds and are never written over the unread file.
    private var pendingRemovals: Set<UUID> = []
    private var hasPendingChanges = false
    /// What this process changed since its last successful write. The share extension keeps its
    /// own copy of the same file, so a write re-reads the stored bookmarks and applies only
    /// these changes on top. See CODE_AUDIT_28 §6.5.
    private var changedFileBookmarks: [UUID: Data] = [:]
    private var changedFolderBookmarks: [UUID: Data] = [:]
    private var removedSinceSave: Set<UUID> = []
    /// Numbers each change and removal in the order it was asked for, before it reaches the
    /// actor: a removal runs on a task of its own and can arrive after a later save for the same
    /// file id. See CODE_AUDIT_30 §3.6.
    private let sequenceCounter = Mutex<UInt64>(0)
    /// The sequence of the last change or removal applied per file id.
    private var appliedSequence: [UUID: UInt64] = [:]

    nonisolated func nextSequence() -> UInt64 {
        sequenceCounter.withLock { value in
            value += 1
            return value
        }
    }

    /// Records `sequence` as the newest operation on `fileId`, or returns `false` when a later
    /// one already ran. An operation without a sequence always runs.
    private func claim(_ sequence: UInt64?, for fileId: UUID) -> Bool {
        guard let sequence else { return true }
        if let applied = appliedSequence[fileId], applied > sequence { return false }
        appliedSequence[fileId] = sequence
        return true
    }

    /// Whether no later operation on `fileId` claimed it during an await.
    private func isCurrent(_ sequence: UInt64?, for fileId: UUID) -> Bool {
        guard let sequence else { return true }
        return appliedSequence[fileId] == sequence
    }

    func bookmarkData(for fileId: UUID, folder: Bool) async -> Data? {
        _ = await fetchIfNeeded()
        return folder ? folderBookmarks[fileId] : fileBookmarks[fileId]
    }

    func changeBookmarks(fileId: UUID, data: Data, folder: Bool, sequence: UInt64? = nil) async {
        guard claim(sequence, for: fileId) else { return }
        let isFetched = await fetchIfNeeded()
        guard isCurrent(sequence, for: fileId) else { return }
        pendingRemovals.remove(fileId)
        removedSinceSave.remove(fileId)
        if folder {
            folderBookmarks[fileId] = data
            changedFolderBookmarks[fileId] = data
        } else {
            fileBookmarks[fileId] = data
            changedFileBookmarks[fileId] = data
        }
        guard isFetched else {
            hasPendingChanges = true
            return
        }
        await save()
    }

    func folders() async -> [UUID] {
        _ = await fetchIfNeeded()
        return Array(folderBookmarks.keys)
    }

    func removeBookmark(fileId: UUID, sequence: UInt64? = nil) async {
        guard claim(sequence, for: fileId) else { return }
        let isFetched = await fetchIfNeeded()
        guard isCurrent(sequence, for: fileId) else { return }
        fileBookmarks.removeValue(forKey: fileId)
        folderBookmarks.removeValue(forKey: fileId)
        changedFileBookmarks.removeValue(forKey: fileId)
        changedFolderBookmarks.removeValue(forKey: fileId)
        removedSinceSave.insert(fileId)
        guard isFetched else {
            pendingRemovals.insert(fileId)
            hasPendingChanges = true
            return
        }
        await save()
    }

    /// - Returns: `false` while the stored bookmarks cannot be read. The read is retried on the
    ///   next call; a failed read is never taken as "no bookmarks". See CODE_AUDIT_23 §5.5.
    private func fetchIfNeeded() async -> Bool {
        guard !didFetch else { return true }
        var isFetched = await fetchTask.value
        if !isFetched, !didFetch {
            isFetched = await itemController.fetch()
        }
        guard !didFetch else { return true }
        guard isFetched else { return false }
        // An entry that is stored but cannot be decoded (a changed `Bookmarks` shape) reads as
        // "no bookmarks"; the next save would write a fresh row over it. It counts as a failed
        // read instead: nothing is marked fetched or saved, and the changes stay in memory.
        // See CODE_AUDIT_24 §5.12.
        guard await !itemController.isUndecodable(id: Self.deviceId),
              await !itemController.isUndecodable(id: Self.folderId) else {
            Logger.bookmarkStore.error("The stored bookmarks cannot be decoded and are left untouched")
            return false
        }
        let storedFiles = await itemController.read(id: Self.deviceId)?.bookmarks
        let storedFolders = await itemController.read(id: Self.folderId)?.bookmarks
        var fileData = storedFiles ?? [:]
        var folderData = storedFolders ?? [:]
        var seededFiles: [UUID: Data] = [:]
        var seededFolders: [UUID: Data] = [:]
        if storedFiles == nil, storedFolders == nil, let seedController {
            guard await seedController.fetch() else { return false }
            seededFiles = await seedController.read(id: Self.deviceId)?.bookmarks ?? [:]
            seededFolders = await seedController.read(id: Self.folderId)?.bookmarks ?? [:]
            fileData = seededFiles
            folderData = seededFolders
        }

        guard !didFetch else { return true }
        if !seededFiles.isEmpty || !seededFolders.isEmpty {
            // Written at once, so this store stands on its own from here on.
            changedFileBookmarks = seededFiles.merging(changedFileBookmarks) { _, new in new }
            changedFolderBookmarks = seededFolders.merging(changedFolderBookmarks) { _, new in new }
            hasPendingChanges = true
        }
        fileBookmarks = fileData.merging(fileBookmarks) { _, new in new }
        folderBookmarks = folderData.merging(folderBookmarks) { _, new in new }
        for fileId in pendingRemovals {
            fileBookmarks.removeValue(forKey: fileId)
            folderBookmarks.removeValue(forKey: fileId)
        }
        didFetch = true
        if hasPendingChanges {
            hasPendingChanges = false
            pendingRemovals = []
            await save()
        }
        return true
    }

    private var isSaving = false
    private var needsSave = false

    /// Rewrites the whole store, coalescing changes that arrive while a write is in flight into
    /// one follow-up write instead of one full rewrite per change. See CODE_AUDIT_15 §5.5.
    private func save() async {
        if isSaving {
            needsSave = true
            return
        }
        isSaving = true
        repeat {
            needsSave = false
            // The stored file may have been written by the other process since it was read.
            guard await itemController.fetch(),
                  await !itemController.isUndecodable(id: Self.deviceId),
                  await !itemController.isUndecodable(id: Self.folderId) else {
                Logger.bookmarkStore.error("The stored bookmarks cannot be read again; the changes stay pending")
                hasPendingChanges = true
                break
            }
            let storedFiles = await itemController.read(id: Self.deviceId)?.bookmarks ?? [:]
            let storedFolders = await itemController.read(id: Self.folderId)?.bookmarks ?? [:]
            // What this write carries. A change or removal that arrives during the awaits below
            // stays in the change sets for the follow-up write instead of being cleared
            // unwritten. See CODE_AUDIT_30 §3.1.
            let writtenFiles = changedFileBookmarks
            let writtenFolders = changedFolderBookmarks
            let writtenRemovals = removedSinceSave
            var file = storedFiles.merging(writtenFiles) { _, new in new }
            var folder = storedFolders.merging(writtenFolders) { _, new in new }
            for fileId in writtenRemovals {
                file.removeValue(forKey: fileId)
                folder.removeValue(forKey: fileId)
            }
            fileBookmarks = file
            folderBookmarks = folder
            await itemController.replace(data: Bookmarks(id: Self.deviceId, bookmarks: file))
            await itemController.replace(data: Bookmarks(id: Self.folderId, bookmarks: folder))
            let isWritten = await itemController.save()
            // The in-memory bookmarks keep what changed during the write.
            fileBookmarks.merge(changedFileBookmarks) { _, new in new }
            folderBookmarks.merge(changedFolderBookmarks) { _, new in new }
            for fileId in removedSinceSave {
                fileBookmarks.removeValue(forKey: fileId)
                folderBookmarks.removeValue(forKey: fileId)
            }
            if isWritten {
                for (fileId, data) in writtenFiles where changedFileBookmarks[fileId] == data {
                    changedFileBookmarks.removeValue(forKey: fileId)
                }
                for (fileId, data) in writtenFolders where changedFolderBookmarks[fileId] == data {
                    changedFolderBookmarks.removeValue(forKey: fileId)
                }
                // A file id changed again during the write left `removedSinceSave` then; one
                // removed again during it is still pending, but the written file lacks it too.
                removedSinceSave.subtract(writtenRemovals)
            } else {
                // A failed write keeps the changes to be written with the next one.
                Logger.bookmarkStore.error("The bookmark store could not be written; the changes stay pending")
                hasPendingChanges = true
            }
        } while needsSave
        isSaving = false
    }
}

/// The security-scoped bookmarks of one module, in one store for the App Group and one for
/// iCloud Drive. The store of `FileStorage.mode` is used.
public struct FileBookmarkController: Sendable {
    public init(module: String, priority: TaskPriority = .utility) {
        self.init(name: FileBookmarkController.name(from: module), priority: priority)
    }

    public init(name: String, priority: TaskPriority = .utility) {
        self.init(name: name, priority: priority, mode: { FileStorage.mode }, roots: { .current })
    }

    init(
        name: String,
        priority: TaskPriority,
        mode: @escaping @Sendable () -> FileStorageMode,
        roots: @escaping @Sendable () -> FileStorageRoots
    ) {
        self.priority = priority
        self.mode = mode
        self.roots = roots
        // The App Group store keeps the name the one store had, and the iCloud store starts
        // with its bookmarks: they were shared by both databases until now.
        appGroupModel = FileBookmarkModel(name: name, priority: priority)
        iCloudModel = FileBookmarkModel(name: FileBookmarkController.iCloudName(of: name), priority: priority, seedName: name)
    }

    private let appGroupModel: FileBookmarkModel
    private let iCloudModel: FileBookmarkModel
    private let mode: @Sendable () -> FileStorageMode
    private let roots: @Sendable () -> FileStorageRoots
    let priority: TaskPriority

    var fileBookmarkModel: FileBookmarkModel {
        mode() == .iCloud ? iCloudModel : appGroupModel
    }

    static func name(from module: String) -> String {
        module.dropLast().lowercased() + "Bookmarks"
    }

    static func iCloudName(of name: String) -> String {
        name + "ICloud"
    }
}

extension FileBookmarkController {
    func folders() async -> [UUID] {
        await fileBookmarkModel.folders()
    }

    func loadBookmark(fileId: UUID, folder: Bool = false) async -> URL? {
        guard let data = await fileBookmarkModel.bookmarkData(for: fileId, folder: folder) else { return nil }
        return await loadBookmark(fileId: fileId, data: data, folder: folder)
    }
    
    /// `@concurrent`, like `saveBookmark`: resolving and creating a security-scoped bookmark is
    /// IPC that ran on the caller's (often the main) actor. See CODE_AUDIT_21 §3.7.
    @concurrent
    private func loadBookmark(fileId: UUID, data: Data, folder: Bool = false) async -> URL? {
        do {
#if os(macOS)
            let options = URL.BookmarkResolutionOptions.withSecurityScope
#else
            let options: URL.BookmarkResolutionOptions = []
#endif
            var isStale = false
            let url = try URL(resolvingBookmarkData: data, options: options, relativeTo: nil, bookmarkDataIsStale: &isStale)
            guard !roots().belongsToOtherStorage(url, mode: mode()) else { return nil }
            if isStale {
                Logger.bookmarkStore.info("Stale Bookmark: \(url.absoluteString, privacy: .private)")
                let securityScope = url.startSecurityScopedAccess()
                defer { securityScope.stop() }
                // The resolved URL is usable even when the refresh cannot be saved.
                // See CODE_AUDIT_23 §5.25.
                do {
                    try await saveBookmark(fileId: fileId, fileUrl: url, folder: folder)
                } catch {
                    Logger.bookmarkStore.error("Refreshing stale Bookmark: \(fileId, privacy: .public) with error: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                }
            }
            return url
        } catch {
            Logger.bookmarkStore.error("Resolving Bookmark: \(fileId, privacy: .public) with error: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
        }
        return nil
    }
    
    @concurrent
    func saveBookmark(fileId: UUID, fileUrl: URL, folder: Bool = false) async throws {
        // Numbered when asked for, so a removal asked for later wins. See CODE_AUDIT_30 §3.6.
        let model = fileBookmarkModel
        let sequence = model.nextSequence()
#if os(macOS)
        let options = URL.BookmarkCreationOptions.withSecurityScope
#else
        let options = URL.BookmarkCreationOptions.suitableForBookmarkFile
#endif
        let data = try fileUrl.bookmarkData(
            options: options,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        await model.changeBookmarks(fileId: fileId, data: data, folder: folder, sequence: sequence)
    }

    /// The removal runs on a task of its own; its sequence is taken now, so a save for the same
    /// file id that is asked for later is never removed by it. See CODE_AUDIT_30 §3.6.
    func removeBookmark(fileId: UUID) {
        let model = fileBookmarkModel
        let sequence = model.nextSequence()
        Task(priority: priority) {
            await model.removeBookmark(fileId: fileId, sequence: sequence)
        }
    }
}
