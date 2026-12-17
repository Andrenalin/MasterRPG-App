// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PdfRPG
import PhotoRPG

extension MapRootModel {
    /// The real modules behind "New Map from PDF": the PDF module's reader and this module's save.
    @MainActor
    var pdfImportSteps: MapPdfImportSteps {
        MapPdfImportSteps(
            read: { [pdfRoot] pdfId, progress in
                try await pdfRoot.mapContent(for: pdfId, progress: progress)
            },
            save: { [weak self] content, progress in
                guard let self, let outcome = await saveImportedMaps(content, progress: progress) else { return nil }
                await describeImportedMaps(outcome.maps, pdfName: outcome.pdfName, language: outcome.language) {
                    progress(AdventurePdfProgress(step: .describing, completed: $0, total: $1))
                }
                return outcome
            }
        )
    }

    /// The extractor of this module: a Map is analyzed from its rooms and the description of its picture.
    @MainActor
    public var summaryExtractor: ImportedSummaryExtractor {
        let controller = itemController
        let photoRoot = photoRoot
        return ImportedSummaryExtractor(
            module: .map,
            itemController: controller,
            editController: editController,
            entriesText: { itemId in
                guard let model = controller.itemSync(for: itemId) else { return "" }
                return MapSheetText.text(for: model, photoRoot: photoRoot)
            }
        )
    }

    /// The maps of an import to be described, and their Photos before them (the text of a Map has the description of its
    /// picture), in the language of the PDF.
    @MainActor
    func summaryGroups(of maps: [MapPdfImportedMap]) -> [ImportedSummaryExtractor.Group] {
        [
            photoRoot.summaryGroup(of: maps.compactMap { map in map.photoId.map { ($0, map.page) } }),
            ImportedSummaryExtractor.Group(
                extractor: summaryExtractor,
                items: maps.map { ImportedSummaryExtractor.Item(id: $0.id, page: $0.page) }
            )
        ]
    }

    /// Runs "Extract Information" on the maps of an import and their Photos.
    @MainActor
    private func describeImportedMaps(
        _ maps: [MapPdfImportedMap], pdfName: String, language: OutputLanguage, progress: (Int, Int) -> Void
    ) async {
        await ImportedSummaryExtractor.run(summaryGroups(of: maps), pdfName: pdfName, language: language, progress: progress)
    }

    /// Saves the maps a PDF was read into, in the library also during a game. The maps go into a folder named like the PDF
    /// (a lone map is not put in a folder). A map has the picture of its level as its background (a Photo, made here), the
    /// rooms of its key as entries without a place on the picture, and the text before the first room as its description.
    /// Nothing is saved before this call, so a cancelled import leaves nothing behind.
    /// - Parameter filesPhotos: the Photos go into a Photo folder named like the PDF too; `false` when the caller files
    ///   them with the other Photos of its import.
    @MainActor
    func saveImportedMaps(_ content: PdfMapContent, filesPhotos: Bool = true, progress: AdventurePdfProgressHandler? = nil) async -> MapPdfImportOutcome? {
        guard !content.isEmpty else { return nil }
        let pdfName = content.name.trimmingCharacters(in: .whitespacesAndNewlines)
        progress?(AdventurePdfProgress(step: .savingPictures, completed: 0, total: content.maps.count))
        var models: [MapModel] = []
        var imported: [MapPdfImportedMap] = []
        for (done, map) in content.maps.enumerated() {
            if let (model, roomIds, photoId) = await makeModel(of: map) {
                models.append(model)
                imported.append(MapPdfImportedMap(id: model.id, name: model.name, mapIndex: map.mapIndex, roomIds: roomIds, photoId: photoId, page: map.page))
            }
            progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: content.maps.count))
        }
        guard let first = models.first else { return nil }

        var folder: MapModel?
        if models.count > 1 {
            let model = MapModel(
                id: UUID(),
                name: pdfName.isEmpty ? String(localized: "Maps from PDF", bundle: .module) : pdfName,
                category: .folder
            )
            itemController.replace(model: model, isInsert: true, forceSave: true)
            folder = model
        }
        for model in models {
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            if let folder { editController.addItem(itemId: model.id, parentId: folder.id) }
        }
        if filesPhotos {
            await photoRoot.fileImportedPhotos(imported.compactMap(\.photoId), folderName: pdfName)
        }
        return MapPdfImportOutcome(
            folderId: folder?.id,
            firstMapId: first.id,
            folderName: folder?.name ?? first.name,
            mapCount: models.count,
            maps: imported,
            pdfName: pdfName,
            language: content.language
        )
    }

    /// The maps of a PDF that another import read (the levels of an Adventure), saved like "New Map from PDF" does. Gives the
    /// Map each level became, by the level's `AdventureMap.mapIndex`, so the caller can link it.
    @MainActor
    public func importPdfMaps(_ content: PdfMapContent) async -> [Int: MapPdfImportedMap] {
        let outcome = await saveImportedMaps(content, filesPhotos: false)
        return Dictionary(uniqueKeysWithValues: (outcome?.maps ?? []).map { ($0.mapIndex, $0) })
    }

    /// A Map whose background is the existing Photo `photoId` (a picture of a PDF that the review of an Adventure says is a
    /// map): no rooms, the size of the photo. Saved in the library also during a game.
    /// - Returns: the id of the Map.
    @MainActor
    public func addMap(named name: String, photoId: UUID) async -> UUID {
        let model = MapModel(id: UUID(), name: name, description: "", entries: [], degrees: 0)
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        editController.createHexMap(model: model, hexMapScale: 0)
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        return model.id
    }

    /// A new Map named `name` without a picture and without rooms (the review of an Adventure from PDF makes one from the text
    /// of an entry and adds the entry as a room). Saved in the library also during a game.
    /// - Returns: the id of the Map.
    @MainActor
    public func addMap(named name: String) -> UUID {
        let model = MapModel(id: UUID(), name: name, description: "", entries: [], degrees: 0)
        editController.createHexMap(model: model, hexMapScale: 0)
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        return model.id
    }

    /// Makes the existing Photo `photoId` the background of the Map `mapId`, which takes the size of the photo (a Photo the
    /// review of an Adventure from PDF gives to a Map that has none).
    @MainActor
    public func setBackground(_ photoId: UUID, ofMap mapId: UUID) async {
        guard let model = itemController.copy(of: mapId) else { return }
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        itemController.replace(model: model, isInsert: false, forceSave: true)
    }

    /// The Map of one level: its picture is saved as a Photo (a picture that cannot be written leaves no Map), and the map
    /// takes the size of the photo. Gives the ids of the room entries too, in the order of `map.rooms`, and the Photo.
    @MainActor
    private func makeModel(of map: AdventureMap) async -> (model: MapModel, roomIds: [UUID], photoId: UUID)? {
        guard let photoId = await photoRoot.addPhoto(data: map.picture.data, name: map.picture.name) else { return nil }
        // The title of a room is printed in capitals ("ZWEITER STOCK - MAGIERGEMÄCHER"): it is written like a name.
        let rooms = map.rooms.map { MapEntryModel(id: UUID(), name: AdventureTitleCase.normalized($0.name), content: $0.content, coordinates: []) }
        let model = MapModel(id: UUID(), name: map.name, description: map.description, entries: rooms, degrees: 0)
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        editController.createHexMap(model: model, hexMapScale: 0)
        return (model, rooms.map(\.id), photoId)
    }
}

#endif
