// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// The maps already behind frames of a map, and behind frames of those, with where each lies on the first one.
    @MainActor
    func atlasRegions(of overviewId: UUID) async -> [MapAtlasRegion] {
        var regions: [MapAtlasRegion] = []
        var visited: Set<UUID> = [overviewId]
        var open = [(mapId: overviewId, rect: CGRect(x: 0, y: 0, width: 1, height: 1), canHoldMaps: true)]
        while let next = open.popLast() {
            let record = storedRecord(of: next.mapId)
            for frame in record?.areas ?? [] {
                let target = record?.links?[frame.spot] ?? MapDrilldownId.id(next.mapId, frame.spot)
                guard visited.insert(target).inserted else { continue }
                _ = await itemControllable.item(for: target)
                guard let map = itemController.itemSync(for: target, noGame: true), !map.isHidden else { continue }
                let rect = MapPictureAtlas.absolute(frame.rect, in: next.rect)
                // A map the import did not make shows more or less than its frame, so nothing is placed on it.
                let canHoldMaps = next.canHoldMaps && frame.coveredBy == target
                regions.append(MapAtlasRegion(mapId: target, name: map.name, rect: rect, canHoldMaps: canHoldMaps))
                open.append((target, rect, canHoldMaps))
            }
        }
        return regions
    }

    /// Makes a map of each step's picture and draws the frame that opens it on its parent. The new maps and their Photos are
    /// filed in folders. Stops early when the task is cancelled; what is made stays, with its frames.
    ///
    /// - Parameter picture: the name and the JPEG or other picture file of a step's picture.
    /// - Returns: the ids of the new maps.
    @MainActor
    @discardableResult
    func saveAtlas(
        _ steps: [MapAtlasStep], overviewId: UUID, picture: (UUID) -> (name: String, data: Data)?,
        progress: (Int) -> Void = { _ in }
    ) async -> [UUID] {
        var mapIds: [UUID: UUID] = [:]
        var made: [UUID] = []
        for (done, step) in steps.enumerated() {
            guard !Task.isCancelled else { break }
            let parentId: UUID? = switch step.parent {
            case .overview: overviewId
            case let .map(id): id
            case let .picture(id): mapIds[id]
            }
            // A map whose parent could not be made is left out with it.
            guard let parentId, let source = picture(step.pictureId) else { continue }
            var frame = MapAreaFrame(rect: step.rect)
            let mapId = MapDrilldownId.id(parentId, frame.spot)
            frame.coveredBy = mapId
            if await savePictureMap(source.data, name: source.name, mapId: mapId, parentMapId: parentId) {
                mapIds[step.pictureId] = mapId
                made.append(mapId)
                // Right after the map: an import that ends early, even by a crash, leaves no map without its frame.
                await updateRecord(of: parentId) { [frame] record in
                    record.areas = (record.areas ?? []) + [frame]
                    var links = record.links ?? [:]
                    links[frame.spot] = mapId
                    record.links = links
                }
                await addToWorld([mapId], openedFrom: parentId, isNew: true)
            }
            progress(done + 1)
        }
        // Maps of a world are in the world's folder by now.
        if storedRecord(of: overviewId)?.world == nil {
            await fileAtlas(made, overviewId: overviewId)
        }
        return made
    }

    /// Puts the maps of one import into a folder named after their overview map, and their Photos too.
    @MainActor
    private func fileAtlas(_ mapIds: [UUID], overviewId: UUID) async {
        guard mapIds.count > 1 else { return }
        let overview = itemController.itemSync(for: overviewId, noGame: true)?.name ?? ""
        let name = String(localized: "\(overview) – Maps", bundle: .module)
        let photoIds = mapIds.compactMap { itemController.itemSync(for: $0, noGame: true)?.photoId }
        await fileGeneratedMaps(mapIds, photoIds: photoIds, folderName: name)
        await itemController.save()
    }
}

#endif
