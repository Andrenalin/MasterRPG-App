// @copyright André Trettin

import CoreRPG
import Foundation
import CoreData
import SwiftUI

struct DataController: DataPersistenceControllable {
    @MainActor init(context: NSManagedObjectContext, token: String) {
        self.dataController = CoreDataController<MapModel, RPGMap>(
            context: context,
            // Core Data relationship names, not the Swift convenience wrappers
            // (entryModels etc.) — unknown key paths are silently ignored and
            // the prefetch never happens.
            relationshipKeyPaths: [
                "entries",
                "entries.coordinates",
                "mapPins",
                "mapPins.location",
                "displayConfig",
                "displayConfig.tileCoordinates"
            ]
        )
        self.token = token
    }

    let dataController: CoreDataController<MapModel, RPGMap>
    let token: String
}

extension DataController: CoreDataSnapshotPersistable {
    // MARK: managed object -> snapshot (context queue)

    @Sendable
    func mapSnapshot(_ model: RPGMap, token: String) -> MapSnapshot {
        let mapId = repairedUuid(of: model, at: \.uuid)
        // Before anything is read: entries with a shared uuid lose one of their rows on the next change.
        MapDuplicateIdRepair.repair(entries: model.entryModels)
        var snapshot = MapSnapshot(
            id: mapId,
            name: CRDT(wrappedValue: model.name ?? ""),
            description: CRDT(wrappedValue: model.information ?? ""),
            tags: CRDT(string: model.tags ?? "", defaultValue: tags(from: model.tags)),
            category: CRDT(string: model.mapCategory ?? "", defaultValue: ItemListCategory.dungeon),
            displayState: Int(model.displayState),
            entries: CRDTDataUpdate(wrappedValue: map(model.entryModels), update: CRDT(string: model.entriesUpdate ?? "", defaultValue: UUID())),
            displayConfig: CRDTDataUpdate(wrappedValue: map(model.displayConfig, mapId: mapId), update: CRDT(string: model.displayConfigUpdate ?? "", defaultValue: UUID())),
            photoId: CRDTDataUpdate(wrappedValue: model.photoUUID, update: CRDT(string: model.mapUpdate ?? "", defaultValue: UUID())),
            width: model.width,
            height: model.height,
            mapPins: CRDTDataUpdate(wrappedValue: map(model.mapPinModels), update: CRDT(string: model.mapPinsUpdate ?? "", defaultValue: UUID())),
            walls: MapDuplicateIdRepair.repair(walls: MapWallPersistenceCodec.decode(model.wallsData)),
            pinScale: model.pinScale,
            hexMapScale: CRDT(string: model.hexMapScale ?? "", defaultValue: 0.0),
            scale: 1,
            degrees: model.degrees?.doubleValue ?? 0,
            parentId: model.parentId,
            hasRecordedDegrees: model.degrees != nil,
            sceneObjectId: model.sceneObjectUUID,
            isSceneOnTable: model.isSceneOnTable,
            pixelsPerMeter: model.pixelsPerMeter,
            terrain: MapTerrain(storedData: model.terrainData),
            flashlight: MapFlashlight(storedData: model.flashlightData)
        )
        snapshot.generation = MapGeneratorRecord(storedData: model.generatorData)
        return snapshot
    }

    // MARK: snapshot -> managed object (context queue)

    @Sendable
    func applySnapshot(_ snapshot: MapSnapshot, into model: RPGMap) {
        model.uuid <=> snapshot.id
        model.name <=> snapshot.name.rawValue
        model.information <=> snapshot.description.rawValue
        model.tags <=> snapshot.tags.rawValue
        model.mapCategory <=> snapshot.category.rawValue
        model.displayState <=> Int32(clamping: snapshot.displayState)
        unequalSet(lhs: &model.entriesUpdate, rhs: snapshot.entries.$update.rawValue) {
            // Deleting a dropped entry cascades to its coordinates.
            model.entryModels = model.syncEntries(
                incoming: snapshot.entries.wrappedValue,
                current: model.entryModels,
                childId: { $0.id },
                map: { self.map($0, into: $1, index: $2) }
            )
        }
        unequalSet(lhs: &model.displayConfigUpdate, rhs: snapshot.displayConfig.$update.rawValue) {
            guard let displayConfig = model.displayConfigOrNew(for: snapshot.id) else { return }
            self.map(snapshot.displayConfig.wrappedValue, into: displayConfig)
            model.displayConfig = displayConfig
        }
        unequalSet(lhs: &model.mapUpdate, rhs: snapshot.photoId.$update.rawValue) {
            model.photoUUID = snapshot.photoId.wrappedValue
            model.width = snapshot.width
            model.height = snapshot.height
        }
        unequalSet(lhs: &model.mapPinsUpdate, rhs: snapshot.mapPins.$update.rawValue) {
            // Deleting a dropped pin cascades to its location.
            model.mapPinModels = model.syncEntries(
                incoming: snapshot.mapPins.wrappedValue,
                current: model.mapPinModels,
                childId: { $0.id },
                map: { self.map($0, into: $1, index: $2) }
            )
        }
        if let wallsData = MapWallPersistenceCodec.encode(snapshot.walls) {
            model.wallsData <=> wallsData
        }
        // An unrecorded rotation stays nil in the store; the repair records it from the photo.
        if snapshot.hasRecordedDegrees, model.degrees?.doubleValue != snapshot.degrees {
            model.degrees = NSNumber(value: snapshot.degrees)
        }
        model.pinScale <=> snapshot.pinScale
        model.hexMapScale <=> snapshot.hexMapScale.rawValue
        model.parentId <=> snapshot.parentId
        model.sceneObjectUUID <=> snapshot.sceneObjectId
        model.isSceneOnTable <=> snapshot.isSceneOnTable
        model.pixelsPerMeter <=> snapshot.pixelsPerMeter
        let terrainData = snapshot.terrain?.storedData
        if model.terrainData != terrainData { model.terrainData = terrainData }
        let flashlightData = snapshot.flashlight?.storedData
        if model.flashlightData != flashlightData { model.flashlightData = flashlightData }
        let generatorData = snapshot.generation?.storedData
        if model.generatorData != generatorData { model.generatorData = generatorData }
    }


    // MARK: model <-> snapshot (MainActor)

    @MainActor
    func makeModel(from snapshot: MapSnapshot) -> MapModel {
        snapshot.makeModel()
    }

    @MainActor
    func makeSnapshot(from model: MapModel) -> MapSnapshot {
        MapSnapshot(model)
    }

    // MARK: - MapEntryModel

    private func map(_ model: [RPGMapEntry]) -> [MapEntryModel] {
        model.sorted { $0.index < $1.index }.map { map($0) }
    }

    private func map(_ model: RPGMapEntry) -> MapEntryModel {
        MapEntryModel(
            id: repairedUuid(of: model, at: \.uuid),
            name: CRDT(string: model.name ?? "", defaultValue: ""),
            content: CRDT(string: model.content ?? "", defaultValue: ""),
            coordinates: CRDTDataUpdate(wrappedValue: map(model.coordinateModels), update: CRDT(string: model.coordinatesUpdate ?? "", defaultValue: UUID())),
            isHexGrid: model.isHexGrid,
            // The flag wins: an entry saved before the room type has the type's default.
            roomType: MapRoomType(rawValue: Int(model.roomType)) ?? .room,
            textureId: model.textureId,
            // 0 is the stored "no height of its own".
            standingHeight: model.standingHeight > 0 ? model.standingHeight : nil,
            standingBase: model.standingBase > 0 ? model.standingBase : nil,
            // 0 is the stored "no furniture".
            furnitureKind: MapFurnitureKind(rawValue: Int(model.furnitureKind)),
            isShown: model.isShown
        )
    }

    private func map(_ models: [RPGPosition]) -> [CGPoint] {
        models.sorted { $0.index < $1.index }.map { CGPoint(x: $0.xPos, y: $0.yPos) }
    }

    /// The config id without a stored row and the border id (never stored) are derived from the
    /// map id. Random ids feed `isSame` and the content digest, so the same map got a new content
    /// version on every read: resent after a master restart, replaced on every CloudKit sync and
    /// reported as changed by import review. See CODE_AUDIT_31 §5.25.
    private func map(_ model: RPGDisplayConfig?, mapId: UUID) -> DisplayConfigModel {
        let color: CodableColor? = JSONString.decode(text: model?.color)
        return DisplayConfigModel(
            id: model?.uuid ?? DeterministicUUID.uuid(hashing: "map-display-config:\(mapId.uuidString)", version: .v8),
            tileCoordinates: map(
                model?.tileCoordinateModels ?? []),
            color: color?.color ?? .black,
            border: map(border: model?.borderColor, thickness: model?.borderThickness ?? 0, mapId: mapId)
        )
    }

    private func map(border colorText: String?, thickness: CGFloat, mapId: UUID) -> DisplayBorderViewModel {
        let id = DeterministicUUID.uuid(hashing: "map-display-border:\(mapId.uuidString)", version: .v8)
        guard let colorText else {
            return DisplayBorderViewModel(id: id, thickness: 0)
        }
        let color: CodableColor? = JSONString.decode(text: colorText)

        return DisplayBorderViewModel(id: id, thickness: thickness, color: color?.color ?? .clear)
    }

    private func map(_ model: [RPGMapPin]) -> [MapPinModel] {
        model.sorted { $0.index < $1.index }.map { map($0) }
    }

    private func map(_ model: RPGMapPin) -> MapPinModel {
        let color: CodableColor? = JSONString.decode(text: model.color)
        return MapPinModel(
            id: repairedUuid(of: model, at: \.uuid),
            name: model.name ?? "",
            color: color?.color ?? .red,
            photoId: model.photoUUID,
            characterId: model.characterId,
            location: CGPoint(x: model.location?.xPos ?? 0.0, y: model.location?.yPos ?? 0.0),
            size: MapPinModel.MapPinSize(rawValue: Int(model.size)) ?? .normal,
            isShown: model.isShown,
            isDead: model.isDead,
            lightRadius: model.lightRadius?.doubleValue,
            vision: model.vision.flatMap { CharacterVision(rawValue: $0.intValue) }
            // healthPercent is deliberately never restored from CoreData — it's
            // game-session-only data (see the matching comment on the save side).
        )
    }

    // MARK: viewmodel -> model

    private func map(_ viewModel: MapEntryModel, into model: RPGMapEntry, index: Int) {
        model.uuid = viewModel.id
        model.name = viewModel.$name.rawValue
        model.content = viewModel.$content.rawValue
        model.index = Int16(clamping: index)
        model.isHexGrid = viewModel.isHexGrid
        model.roomType = Int16(viewModel.roomType.rawValue)
        model.textureId = viewModel.textureId
        model.standingHeight = viewModel.standingHeight ?? 0
        model.standingBase = viewModel.standingBase ?? 0
        model.furnitureKind = Int16(viewModel.furnitureKind?.rawValue ?? 0)
        model.isShown = viewModel.isShown
        unequalSet(lhs: &model.coordinatesUpdate, rhs: viewModel.$coordinates.$update.rawValue) {
            // Positions carry no stable id (the old lookup passed a fresh UUID, so
            // every update created an all-new set and orphaned the previous rows via
            // the Nullify inverse). Reuse by index and delete the surplus instead.
            let oldCoordinates = model.coordinateModels
            model.coordinateModels = viewModel.coordinates.enumerated().compactMap {
                guard let coordinate = $0 < oldCoordinates.count ? oldCoordinates[$0] : model.newCoordinate() else { return nil }
                self.map($1, into: coordinate, index: $0)
                return coordinate
            }
            for coordinate in oldCoordinates.dropFirst(viewModel.coordinates.count) {
                model.managedObjectContext?.delete(coordinate)
            }
        }
    }

    private func map(_ viewModel: CGPoint, into model: RPGPosition, index: Int) {
        // Keep the uuid stable on reused positions — rewriting it dirties every
        // row and forces a full CloudKit re-export of the whole coordinate set.
        if model.uuid == nil {
            model.uuid = UUID()
        }
        model.xPos = viewModel.x
        model.yPos = viewModel.y
        model.index = Int16(clamping: index)
    }

    private func map(_ viewModel: DisplayConfigModel, into model: RPGDisplayConfig) {
        model.uuid = viewModel.id
        model.color = JSONString.encode(value: CodableColor(viewModel.color)) ?? ""

        model.borderColor = JSONString.encode(value: CodableColor(viewModel.borderColor))
        model.borderThickness = viewModel.borderThickness
        // Same reuse-by-index pattern as entry coordinates — the old fresh-UUID
        // lookup orphaned the previous tile set on every update.
        let oldCoordinates = model.tileCoordinateModels
        model.tileCoordinateModels = viewModel.tileCoordinates.enumerated().compactMap {
            guard let coordinate = $0 < oldCoordinates.count ? oldCoordinates[$0] : model.newCoordinate() else { return nil }
            map($1, into: coordinate, index: $0)
            return coordinate
        }
        for coordinate in oldCoordinates.dropFirst(viewModel.tileCoordinates.count) {
            model.managedObjectContext?.delete(coordinate)
        }
    }

    private func map(_ viewModel: MapPinModel, into model: RPGMapPin, index: Int) {
        model.uuid = viewModel.id
        model.name = viewModel.name
        model.color = JSONString.encode(value: CodableColor(viewModel.color)) ?? ""
        model.index = Int16(clamping: index)
        model.photoUUID = viewModel.photoId
        model.characterId = viewModel.characterId

        if let coordinate = model.coordinateOrNew(for: UUID()) {
            map(viewModel.location, into: coordinate, index: 0)
            model.location = coordinate
        }
        model.size = Int16(viewModel.size.rawValue)
        model.isShown = viewModel.isShown
        model.isDead = viewModel.isDead
        if model.lightRadius?.doubleValue != viewModel.lightRadius {
            model.lightRadius = viewModel.lightRadius.map(NSNumber.init(value:))
        }
        if model.vision?.intValue != viewModel.vision?.rawValue {
            model.vision = viewModel.vision.map { NSNumber(value: $0.rawValue) }
        }
        // healthPercent is battle-round, game-session-only data — a computed
        // reading of a linked Character's current hit points, meaningless
        // (and potentially stale/wrong) outside an active game. Never write
        // it to CoreData; explicitly scrub any value a previous build may
        // have persisted rather than merely leaving it untouched.
        model.healthPercent = nil
    }
}
