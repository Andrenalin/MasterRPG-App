// @copyright André Trettin

import CoreRPG
import Foundation

public extension SpaceRootModel {
    /// A new 3D Object with the model file at `fileUrl` (a USDZ another module produced, such as the scan of a building),
    /// saved at once also during a game. The caller keeps its own file.
    /// - Returns: the id of the new item; `nil` when the file could not be attached (the item is then removed again).
    @MainActor
    func addSpace(fileUrl: URL, name: String) async -> UUID? {
        let itemId = await itemControllable.addNew(type: .entry)
        editControllable.reset(name: name, description: nil, tags: nil, itemId: itemId, forceSave: true)
        if await editControllable.resetFile(url: fileUrl, itemId: itemId, forceSave: true) {
            return itemId
        }
        await itemControllable.delete(itemId: itemId)
        return nil
    }
}
