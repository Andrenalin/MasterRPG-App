// @copyright André Trettin

import Foundation
import os.log

/// What a download did.
struct CloudDownloadSummary: Equatable {
    /// Files iCloud was asked for. iCloud finishes them in the background.
    var requested = 0
    /// Remote files now in the cache.
    var downloaded = 0
    /// Remote files now stored in the iCloud folder, the item pointing at them.
    var replaced = 0
    /// Cached copies of remote files that were removed.
    var cacheRemoved = 0
    /// Linked remote files the chosen action had nothing to do for (downloading a cached file,
    /// removing the cache of an uncached one), or whose item changed since the list was shown.
    var skipped = 0
    /// The names of the items whose file could not be had.
    var failed: [String] = []
}

/// Finds the files of a module's items that are not on this device and gets them: asks iCloud for
/// the files in the module folder, downloads linked remote files into the cache, or saves them in
/// the iCloud folder in place of the address. Stateless: the sheet's model holds the state.
struct CloudDownloadController: Sendable {
    let itemController: any ItemControllable
    let editController: any EditControllable

    enum Outcome: Equatable {
        case finished(CloudDownloadSummary)
        /// A game runs, or an import, a repair or another bulk write.
        case busy
    }

    /// Whether the module keeps files at all.
    @MainActor var isAvailable: Bool {
        itemController.fileUrlDataController != nil
    }

    /// The files that are not on this device. Nothing is downloaded or changed.
    /// `nil` when the module has no files or the scan was cancelled.
    @MainActor func scan() async -> CloudDownloadPlan? {
        guard let files = itemController.fileUrlDataController else { return nil }
        var candidates: [CloudDownloadCandidate] = []
        for itemId in itemController.itemDataModel.items {
            guard !Task.isCancelled else { return nil }
            guard let item = itemController.itemSync(for: itemId, noGame: true),
                  !item.isHidden, !item.isFolder,
                  let fileUrl = item.fileUrl, !fileUrl.hasUnconvertedData else { continue }
            switch fileUrl.location {
            case .newCloud:
                candidates.append(CloudDownloadCandidate(
                    id: item.id, name: item.name, location: .newCloud, detail: detail(of: fileUrl),
                    isOnDevice: await files.fileDownloaded(for: fileUrl)
                ))
            case .url where fileUrl.rawUrl.isSupportedRemoteFileUrl:
                candidates.append(CloudDownloadCandidate(
                    id: item.id, name: item.name, location: .url, detail: detail(of: fileUrl),
                    isOnDevice: await files.hasLocalData(for: fileUrl)
                ))
            default:
                continue
            }
        }
        guard !Task.isCancelled else { return nil }
        return CloudDownloadPlan.make(from: candidates)
    }

    /// Gets the files of `plan`. Each item is read again first: the plan is shown to the user and
    /// the library may have changed meanwhile, so an item whose file is already here, or that
    /// points at another file now, is left alone.
    ///
    /// - Parameters:
    ///   - actions: What happens to each linked remote file, by item id; `.download` when an item
    ///     has none. `.replace` changes the permanent library and cannot be undone.
    ///   - progress: Called with the number of entries handled so far.
    @MainActor func apply(
        _ plan: CloudDownloadPlan,
        actions: [UUID: CloudDownloadAction],
        progress: @MainActor (Int) -> Void
    ) async -> Outcome {
        guard !itemController.itemDataModel.isGameMode, let files = itemController.fileUrlDataController else { return .busy }
        // Replacing changes the permanent library; the other actions only touch caches and need no lock.
        if plan.urlFiles.contains(where: { actions[$0.id] == .replace }), DataMutationCoordinator.shared.isActive {
            return .busy
        }

        var result = CloudDownloadSummary()
        var handled = 0
        func advance() {
            handled += 1
            progress(handled)
        }

        // The iCloud requests first: they only start the downloads and return at once, so
        // iCloud works on them while the remote files are fetched.
        for entry in plan.cloudFiles {
            defer { advance() }
            guard !Task.isCancelled else { break }
            guard let fileUrl = currentFileUrl(of: entry, location: .newCloud) else {
                result.skipped += 1
                continue
            }
            do {
                try await files.download(fileUrl: fileUrl)
                result.requested += 1
            } catch {
                Logger.fileStore.error("Cannot request the iCloud download of an item file: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                result.failed.append(entry.name)
            }
        }

        for entry in plan.urlFiles {
            defer { advance() }
            guard !Task.isCancelled else { break }
            guard let fileUrl = currentFileUrl(of: entry, location: .url) else {
                result.skipped += 1
                continue
            }
            do {
                switch actions[entry.id] ?? .download {
                case .download:
                    // Asked again now: a file cached meanwhile has nothing to download.
                    guard !(await files.hasLocalData(for: fileUrl)) else {
                        result.skipped += 1
                        continue
                    }
                    try await files.download(fileUrl: fileUrl)
                    result.downloaded += 1
                case .replace:
                    // The long part first, without the lock: sync batches and imports need not wait for it.
                    if !(await files.hasLocalData(for: fileUrl)) {
                        try await files.download(fileUrl: fileUrl)
                    }
                    if try await replace(entry) {
                        result.replaced += 1
                    } else {
                        result.failed.append(entry.name)
                    }
                case .removeCache:
                    guard await files.hasLocalData(for: fileUrl) else {
                        result.skipped += 1
                        continue
                    }
                    if await files.removeRemoteCache(for: fileUrl) {
                        result.cacheRemoved += 1
                    } else {
                        result.failed.append(entry.name)
                    }
                }
            } catch {
                Logger.fileStore.error("Cannot get the remote file of an item: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                result.failed.append(entry.name)
            }
        }

        if result.replaced > 0 {
            await itemController.save()
        }
        return .finished(result)
    }

    /// Copies the file of `entry` into the iCloud folder and points its item at it, with the lock for bulk writes held.
    @MainActor private func replace(_ entry: CloudDownloadPlan.Entry) async throws -> Bool {
        var token = DataMutationCoordinator.shared.begin()
        while token == nil {
            await DataMutationCoordinator.shared.waitUntilIdle()
            token = DataMutationCoordinator.shared.begin()
        }
        defer {
            if let token { DataMutationCoordinator.shared.end(token) }
        }
        // Again: the item may have changed while its file was loaded.
        guard currentFileUrl(of: entry, location: .url) != nil else { return false }
        return try await editController.replaceRemoteFileWithCloudFile(itemId: entry.id, forceSave: true)
    }

    /// The file of the library item of `entry`, when it is still a visible item with the listed file at `location`.
    @MainActor private func currentFileUrl(of entry: CloudDownloadPlan.Entry, location: FileLocation) -> FileUrl? {
        guard let item = itemController.itemSync(for: entry.id, noGame: true), !item.isHidden,
              let fileUrl = item.fileUrl, fileUrl.location == location, detail(of: fileUrl) == entry.detail else { return nil }
        return fileUrl
    }

    /// Where the file is, as the list shows it.
    @MainActor private func detail(of fileUrl: FileUrl) -> String {
        guard fileUrl.location == .newCloud else { return fileUrl.rawUrl.absoluteString }
        return itemController.fileUrlDataController?.cloudDocumentController.relativeComponents(of: fileUrl.rawUrl)?.joined(separator: "/")
            ?? fileUrl.rawUrl.lastPathComponent
    }
}
