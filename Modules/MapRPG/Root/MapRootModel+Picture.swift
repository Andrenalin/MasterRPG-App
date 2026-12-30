// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import ImageIO
import PhotoRPG

extension MapRootModel {
    /// How far a map turns its picture: what the map has recorded, else what its Photo has.
    func shownDegrees(of map: MapModel, photoId: UUID) async -> Double {
        guard !map.hasRecordedDegrees else { return map.degrees }
        return await photoRoot.fetchPhotoGeometry(for: photoId, useGame: false)?.degrees ?? map.degrees
    }

    /// Saves a picture as a new map that was opened from another one.
    func savePictureMap(_ data: Data, name: String, mapId: UUID, parentMapId: UUID) async -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double,
              let photoId = await photoRoot.addPhoto(data: data, name: name) else { return false }
        let model = MapModel(id: mapId, name: name, description: "", degrees: 0)
        model.generation = MapGeneratorRecord(parentMapId: parentMapId)
        // A camera picture may be stored on its side.
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) > 4
        model.width = isTurned ? height : width
        model.height = isTurned ? width : height
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        // The picture is written already: without this the map waits for the next autosave, and a crash loses it.
        await itemController.save()
        return true
    }
}
