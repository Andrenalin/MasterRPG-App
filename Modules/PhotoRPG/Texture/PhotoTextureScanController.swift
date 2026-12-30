// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation

/// A tile the scan found, with the photo it comes from.
struct PhotoTextureFound: Identifiable, Sendable {
    let id = UUID()
    let sourceId: UUID
    let sourceName: String
    let hit: PhotoTextureHit
}

/// What the texture scan reads from the Photo library and writes back to it.
struct PhotoTextureScanController: Sendable {
    let itemController: ItemController
    let editController: any EditControllable

    /// The photos of the library with a picture file, folders and collections left out.
    @MainActor
    func photoIds() -> [UUID] {
        itemController.itemDataModel.items.filter { itemId in
            guard let item = itemController.itemSync(for: itemId, noGame: true) else { return false }
            return item.category == .entry && item.fileUrl?.mediaKind == .image
        }
    }

    @MainActor
    func name(of photoId: UUID) -> String {
        itemController.itemSync(for: photoId, noGame: true)?.name ?? ""
    }

    /// The longest side of the picture a scan reads: larger than that of an analysis, so that a window of the size the
    /// tiles are meant to have fits into it.
    static let maximumImageSide = 2560

    /// The picture of a photo, bounded; `nil` while its file is only in the cloud or when it cannot be read. The scan
    /// does not download the library.
    @MainActor
    func image(for photoId: UUID) async -> CGImage? {
        await itemController.analysisImage(for: photoId, maximumPixelSize: Self.maximumImageSide)
    }

    /// Makes a Photo of each tile, tagged with the texture and its material, and puts them in the "Textures" folder.
    /// - Returns: the ids of the new photos, and the sources of the tiles whose file could not be written; such a tile
    ///   leaves nothing behind.
    @MainActor
    func add(_ tiles: [PhotoTextureFound]) async -> (photoIds: [UUID], failedSourceIds: Set<UUID>) {
        var added: [UUID] = []
        var failedSourceIds: Set<UUID> = []
        for tile in tiles {
            let photoId = await itemController.addNew(type: .entry)
            editController.reset(
                name: String(localized: "\(tile.hit.material.title) Texture", bundle: .module),
                description: tile.sourceName.isEmpty ? nil : String(localized: "Tile scanned from “\(tile.sourceName)”.", bundle: .module),
                tags: [String(localized: "Texture", bundle: .module), tile.hit.material.title],
                itemId: photoId,
                forceSave: true
            )
            do {
                try await editController.resetFile(data: tile.hit.jpeg, itemId: photoId, path: "", forceSave: true)
                added.append(photoId)
            } catch {
                await itemController.delete(itemId: photoId)
                failedSourceIds.insert(tile.sourceId)
            }
        }
        if let folderId = await textureFolderId(forCount: added.count) {
            for photoId in added {
                editController.addItem(itemId: photoId, parentId: folderId)
            }
        }
        return (added, failedSourceIds)
    }

    /// The "Textures" folder of the library, made when there is none. A lone tile is not put in a folder.
    @MainActor
    private func textureFolderId(forCount count: Int) async -> UUID? {
        guard count > 0 else { return nil }
        let name = String(localized: "Textures", bundle: .module)
        let existing = itemController.itemDataModel.items.first { itemId in
            guard let item = itemController.itemSync(for: itemId, noGame: true) else { return false }
            return item.category == .folder && item.parentId == nil && item.name == name
        }
        if let existing { return existing }
        guard count > 1 else { return nil }
        let folderId = await itemController.addNew(type: .folder)
        editController.reset(name: name, description: nil, tags: nil, itemId: folderId, forceSave: true)
        return folderId
    }
}

#endif
