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

    /// `addPhoto` for an import that may use what the library has: a Photo of the same name with the same file is taken
    /// as it is.
    /// - Parameter excluding: the Photos this import made or uses already.
    /// - Returns: the Photo and whether it was in the library; `nil` when a new one could not be written.
    @MainActor
    func importPhoto(data: Data, name: String, reuses: Bool, excluding: Set<UUID> = []) async -> (id: UUID, isReused: Bool)? {
        if reuses {
            let hash = await FileUrl.computeContentHash(of: data)
            for candidate in itemControllable.importCandidates(named: name, excluding: excluding) {
                if await contentHash(ofPhoto: candidate.id) == hash { return (candidate.id, true) }
            }
        }
        return await addPhoto(data: data, name: name).map { ($0, false) }
    }

    /// The hash of a Photo's file; `nil` without a file, or when it is not on this device.
    @MainActor
    func contentHash(ofPhoto photoId: UUID) async -> String? {
        guard let fileUrl = itemControllable.itemSync(for: photoId, noGame: true)?.fileUrl else { return nil }
        if let hash = fileUrl.contentHash { return hash }
        return try? await itemControllable.fileUrlDataController?.contentHash(for: fileUrl)
    }

    /// Gives a photo a description and tags, saved in the library also during a game. An empty value leaves the field as it is.
    @MainActor
    func setDescription(_ description: String, tags: [String], ofPhoto photoId: UUID) {
        editControllable.reset(
            name: nil, description: description.isEmpty ? nil : description, tags: tags.isEmpty ? nil : tags,
            itemId: photoId, forceSave: true
        )
    }

    /// Puts the photos one import made into a new folder named `folderName` (the PDF), like the Characters, Maps and
    /// Tables of the same import. A lone photo is not put in a folder (`minimumCount` says how many make one; a generated
    /// Adventure files even one); nothing to file makes no folder.
    /// - Returns: the folder's id; `nil` when no folder was made.
    @MainActor
    @discardableResult
    func fileImportedPhotos(_ photoIds: [UUID], folderName: String, minimumCount: Int = 2) async -> UUID? {
        var seen = Set<UUID>()
        let unique = photoIds.filter { seen.insert($0).inserted }
        guard unique.count >= max(minimumCount, 1) else { return nil }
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
