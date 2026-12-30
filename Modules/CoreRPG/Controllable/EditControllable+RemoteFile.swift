// @copyright André Trettin

import Foundation
import UniformTypeIdentifiers
import os.log

// Turns an item that links a remote file into an item with a file of its own in iCloud.

extension EditControllable {
    /// Gives the item a copy of its linked remote file in the module's iCloud folder and points
    /// the item at the copy instead of the address. The remote file is downloaded first when it is
    /// not in the cache. The copy is written before the cached file is removed, so a failure
    /// leaves the item as it was. Queued with the item's other file operations.
    ///
    /// Returns whether the item has a file of its own afterwards: `false` when the item has no
    /// remote file, the download failed, or the item changed while the file was copied.
    @MainActor func replaceRemoteFileWithCloudFile(itemId: UUID, forceSave: Bool) async throws -> Bool {
        try await replaceRemoteFileWithCloudFile(itemId: itemId, forceSave: forceSave, afterCopy: {})
    }

    /// `afterCopy` runs once the file is copied, before the item is checked again; tests change the item there.
    @MainActor internal func replaceRemoteFileWithCloudFile(
        itemId: UUID, forceSave: Bool, afterCopy: @escaping @MainActor @Sendable () -> Void
    ) async throws -> Bool {
        try await enqueueFileOperation(itemId: itemId) {
            try await storeRemoteFileInCloud(itemId: itemId, forceSave: forceSave, afterCopy: afterCopy)
        }.value
    }

    @MainActor private func storeRemoteFileInCloud(itemId: UUID, forceSave: Bool, afterCopy: @MainActor () -> Void) async throws -> Bool {
        guard let fileUrlDataController, let item = editModel(for: itemId),
              let source = item.fileUrl, source.location == .url else { return false }
        var folder = await folderPath(itemId: item.parentId)
        if !folder.isEmpty {
            folder.append("/")
        }
        let baseName = item.name.isEmpty ? "NewData-\(item.id.uuidString)" : item.name
        let fileName = "\(baseName).\(source.copyExtension(fileTypes: fileUrlDataController.fileTypes, fallback: itemControllable.config.filenameExtension))"
        let destination = (URL(string: "/") ?? URL(filePath: "/")).appending(path: folder).appending(component: fileName)

        guard let newFileUrl = try await fileUrlDataController.copyFile(source, fileId: item.id, to: destination) else {
            return false
        }
        // A share page, login wall or captive portal answers with a web page: the item keeps its address.
        if try await fileUrlDataController.isWebPage(newFileUrl) {
            fileUrlDataController.delete(newFileUrl)
            // Not kept as the file of the address either: the next try loads it again.
            _ = await fileUrlDataController.removeRemoteCache(for: source)
            return false
        }
        afterCopy()
        guard let current = editModel(for: itemId), current.fileUrl == source else {
            // The item changed or went while the file was copied: nothing references the copy.
            fileUrlDataController.delete(newFileUrl)
            return false
        }
        // The copy is real, so it is stored on the library item also during a game.
        reset(fileUrl: newFileUrl, itemId: itemId, forceSave: forceSave)
        // The cached copy of the remote file; the bookmark of the new file is kept.
        await fileUrlDataController.deleteReplaced(source, keeping: newFileUrl)
        return true
    }

}

extension FileUrl {
    /// Whether the start of a file is that of an HTML page.
    static func isStartOfWebPage(_ head: Data) -> Bool {
        let text = String(decoding: head, as: UTF8.self).lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        return text.hasPrefix("<") && (text.contains("<!doctype html") || text.contains("<html"))
    }

    /// The extension the copy of a remote file gets: the one the address has when it is a type the
    /// module takes, the module's own otherwise (an address like `…/download?id=7` has none).
    func copyExtension(fileTypes: [UTType], fallback: String) -> String {
        let remoteExtension = rawUrl.pathExtension
        if !remoteExtension.isEmpty,
           let type = UTType(filenameExtension: remoteExtension),
           fileTypes.contains(where: { type.conforms(to: $0) }) {
            return remoteExtension
        }
        return fallback.first == "." ? String(fallback.dropFirst()) : fallback
    }
}
