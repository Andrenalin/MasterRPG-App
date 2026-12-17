// @copyright André Trettin

import CoreRPG
import Foundation

public extension PhotoRootModel {
    /// A new photo item with `data` (the bytes of an image file) as its file, for the imports that
    /// make pictures out of another document: the portrait of a Character from a PDF, the pictures
    /// of an Adventure from a PDF. It is saved at once.
    /// - Returns: the new photo's id; `nil` when the file could not be written (the photo item is
    ///   then removed again, nothing is left behind).
    @MainActor
    func addPhoto(data: Data, name: String, description: String? = nil) async -> UUID? {
        let photoId = await itemControllable.addNew(type: .entry)
        editControllable.reset(name: name, description: description, tags: nil, itemId: photoId, forceSave: true)
        do {
            try await editControllable.resetFile(data: data, itemId: photoId, path: "", forceSave: true)
            return photoId
        } catch {
            await itemControllable.delete(itemId: photoId)
            return nil
        }
    }

    /// Puts the photos one import made into a new folder named `folderName` (the PDF), like the Characters, Maps and
    /// Tables of the same import. A lone photo is not put in a folder; nothing to file makes no folder.
    /// - Returns: the folder's id; `nil` when no folder was made.
    @MainActor
    @discardableResult
    func fileImportedPhotos(_ photoIds: [UUID], folderName: String) async -> UUID? {
        var seen = Set<UUID>()
        let unique = photoIds.filter { seen.insert($0).inserted }
        guard unique.count > 1 else { return nil }
        let trimmed = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderId = await itemControllable.addNew(type: .folder)
        editControllable.reset(
            name: trimmed.isEmpty ? String(localized: "Photos from PDF", bundle: .module) : trimmed,
            description: nil, tags: nil, itemId: folderId, forceSave: true
        )
        for photoId in unique {
            editControllable.addItem(itemId: photoId, parentId: folderId)
        }
        return folderId
    }
}
