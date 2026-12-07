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
}
