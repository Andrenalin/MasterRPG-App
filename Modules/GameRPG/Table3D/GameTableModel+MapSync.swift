// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import PhotoRPG
import RealityKit
import SwiftUI
import os.log

extension GameTableModel {
    // MARK: - Map Sync & Fog of War

    /// Applies the current game map to the table and waits until the *newest* request has finished.
    /// A request superseded by a newer one is cancelled, so this keeps waiting for its successor
    /// instead of returning while the table still shows the previous map. The work belongs to the
    /// model, not the caller: cancelling the calling task does not cancel it.
    func handleMapChange(isGameMaster: Bool) async {
        var task = replaceMapChangeTask(isGameMaster: isGameMaster)
        await task.value
        while let newest = mapChangeTask, newest != task {
            task = newest
            await newest.value
        }
        // The seat's panels start where the map does.
        refreshSeatPanelPositions()
    }

    /// Re-renders the board's fog for a remote map update. Sets the role, then goes through the
    /// same cancel-then-replace choke point every other fog-affecting entry point uses.
    func refreshFogOfWar(isGameMaster: Bool) async {
        updateRole(isGameMaster)
        await replaceFogOfWarTask().value
    }

    /// Loads the pictures of the textures the map's walls, doors and windows use, so the board draws them. A texture photo
    /// the player has not received yet is missing; `refreshStructureTextures()` runs when it arrives.
    private func loadStructureTextures(for mapModel: MapModel) async {
        // The houses of a village or city wear textures too.
        let ids = MapStructureTextureStore.textureIds(of: mapModel.entries).union(mapModel.terrain?.textureIds ?? [])
        await structureTextures.load(ids, from: photoRoot)
    }

    /// A texture photo has reached this device: draws the board again when a texture can be loaded now.
    func refreshStructureTextures() async {
        await replaceFogOfWarTask().value
    }

    /// Records the local role. Rendering (`renderIsGameMaster`) and every permission check read it.
    /// Returns whether it changed.
    @discardableResult
    func updateRole(_ isGameMaster: Bool) -> Bool {
        guard self.isGameMaster != isGameMaster else { return false }
        self.isGameMaster = isGameMaster
        fogSignature = nil
        return true
    }

    /// Cancels any in-flight `performMapChange`, starts a new one, and stores it as the current
    /// `mapChangeTask` — the single choke point both of `handleMapChange`'s independent call sites
    /// route through, so a slower, stale request can't overwrite a newer one's state.
    private func replaceMapChangeTask(isGameMaster: Bool) -> Task<Void, Never> {
        mapChangeTask?.cancel()
        // A recomposite started for the previous map must not finish after this one: its photo
        // load would render the old map under the new map's pins (CODE_AUDIT_31 §3.1).
        fogOfWarTask?.cancel()
        let task = Task { await performMapChange(isGameMaster: isGameMaster) }
        mapChangeTask = task
        return task
    }

    private func performMapChange(isGameMaster: Bool) async {
        updateRole(isGameMaster)

        // A preview never falls back to the game's map: it shows the editor's, or nothing.
        let shownItemId = isPreview ? previewLink?.mapId : mapRoot.mapGameControllable.gameModel.currentItemId
        guard let currentItemId = shownItemId else {
            clearPinSelection()
            clearPinPhoto()
            sharedPhotoPinIds = []
            currentMapId = nil
            clearBoardImage()
            syncPawnsWithMapPins()
            Logger.gameTable.debug("No current map selected in game")
            return
        }

        guard let mapModel = await mapModel(for: currentItemId) else {
            clearPinSelection()
            currentMapId = nil
            clearBoardImage()
            syncPawnsWithMapPins()
            Logger.gameTable.error("Current item is not a MapModel")
            return
        }
        // Re-validate after the suspension above: a newer call may already have superseded this one.
        guard !Task.isCancelled else { return }

        let mapChanged = currentItemId != currentMapId
        let photoMetadata = mapModel.photoId.flatMap(photoMetadata(for:))
        let photoChanged = Self.photoDiffers(
            photoId: mapModel.photoId,
            metadataVersion: photoMetadata?.version,
            metadataDegrees: photoMetadata?.degrees,
            currentPhotoId: currentPhotoId,
            currentVersion: currentPhotoVersion,
            currentDegrees: currentMapDegrees
        )
        if mapChanged {
            clearPinSelection()
            clearPinPhoto()
            sharedPhotoPinIds = []
            // The previous map's image must not survive under the new map's id: if this request is
            // cancelled while the photo loads, the next one has to reload rather than composite the
            // stale image with the new map's rooms.
            currentMapImage = nil
            currentMapVideo = nil
            currentPhotoId = nil
            currentPhotoVersion = nil
            currentMapDegrees = 0
            fogSignature = nil
        }
        currentMapId = currentItemId
        if mapChanged {
            // The reshare baseline follows the shown map on both platforms. Only the flat table
            // set it, once at load: visionOS never had one, and a map change kept the old map's.
            // See CODE_AUDIT_31 §5.48.
            resetReshare()
        }

        if mapChanged || photoChanged || (currentMapImage == nil && !showsPhotoLessBoard(for: mapModel)) {
            await loadMapPhoto(mapModel: mapModel)
        } else {
            await replaceFogOfWarTask().value
        }
        guard !Task.isCancelled else { return }
        syncPawnsWithMapPins()
    }

    /// Loads the map's photo and renders the board. The photo/version/degrees/signature are
    /// committed together, only after the render was applied, so a cancelled or failed load never
    /// leaves state describing an image the board isn't showing.
    private func loadMapPhoto(mapModel: MapModel) async {
        await loadStructureTextures(for: mapModel)
        guard let photoId = mapModel.photoId else {
            currentPhotoId = nil
            currentMapImage = nil
            currentMapVideo = nil
            currentMapDegrees = 0
            currentPhotoVersion = nil
            clearBoardImage()
            fogSignature = renderSignature(of: mapModel, degrees: 0, isGameMaster: renderIsGameMaster)
            Logger.gameTable.debug("Map has no photo")
            return
        }

        let metadata = photoMetadata(for: photoId)
        // The editor's preview reads the library photo; the game's copy may not exist.
        let useGame = !isPreview
        let (image, degrees) = await photoRoot.fetchPhotoImage(for: photoId, useGame: useGame) ?? (nil, 0)
        // A video photo: `image` is its poster frame and the video plays on the board.
        let video = image == nil ? nil : await photoRoot.fetchPhotoPlayback(for: photoId, useGame: useGame)
        guard !Task.isCancelled, currentMapId == mapModel.id else { return }
        guard let image else {
            // Deliberately remembers nothing about the failed photo: the board stays empty
            // (`currentMapImage == nil`), and every later sync retries the load. That retry is how a
            // photo file that arrives after the map is noticed, since its metadata can be known
            // before its bytes are. See CODE_AUDIT_26 §5.16.
            clearBoardImage()
            Logger.gameTable.error("Failed to load photo for the current map")
            return
        }

        let signature = renderSignature(of: mapModel, degrees: degrees, isGameMaster: renderIsGameMaster)
        guard await renderBoard(image: image, video: video, degrees: degrees, mapModel: mapModel),
              currentMapId == mapModel.id else { return }
        currentPhotoId = photoId
        currentMapImage = image
        currentMapVideo = video
        currentMapDegrees = degrees
        currentPhotoVersion = metadata?.version
        fogSignature = signature
        Logger.gameTable.debug("Map updated (rotation: \(degrees, privacy: .public)°, GM: \(self.isGameMaster, privacy: .public))")
    }

    /// Cancels any in-flight fog recomposite, starts a new one, and stores it as the current
    /// `fogOfWarTask` — the single choke point every fog-affecting entry point routes through so
    /// overlapping requests (rapid room toggling, a remote update mid-toggle) supersede rather than
    /// race each other. Callers that need the result await the returned task directly instead of
    /// re-reading `fogOfWarTask`, which a nested call may already have replaced.
    @discardableResult
    func replaceFogOfWarTask() -> Task<Void, Never> {
        fogOfWarTask?.cancel()
        let task = Task { await updateFogOfWar() }
        fogOfWarTask = task
        return task
    }

    /// Whether the board shows another photo than the map names. A photo-less map has no
    /// metadata: `nil` degrees compared unequal to the stored 0, so every sync reloaded it and the
    /// CODE_AUDIT_30 §7.9 no-reload path never ran. See CODE_AUDIT_31 §5.48.
    nonisolated static func photoDiffers(
        photoId: UUID?,
        metadataVersion: Int?,
        metadataDegrees: Double?,
        currentPhotoId: UUID?,
        currentVersion: Int?,
        currentDegrees: Double
    ) -> Bool {
        guard photoId == currentPhotoId else { return true }
        guard photoId != nil else { return false }
        return metadataVersion != currentVersion || (metadataDegrees ?? currentDegrees) != currentDegrees
    }

    /// Whether the board already shows `mapModel` without a photo: an empty board for exactly
    /// these rooms. A photo-less map then has nothing to load; it went through `loadMapPhoto`
    /// (and cleared the board) on every update. See CODE_AUDIT_30 §7.9.
    private func showsPhotoLessBoard(for mapModel: MapModel) -> Bool {
        mapModel.photoId == nil && currentPhotoId == nil && currentMapImage == nil
            && fogSignature == renderSignature(of: mapModel, degrees: 0, isGameMaster: renderIsGameMaster)
    }

    /// Rebuilds fog only when a value that affects the rendered board changed. Checks cancellation
    /// after every suspension point so a recomposite superseded by a newer one can't apply its
    /// now-stale result on top.
    private func updateFogOfWar() async {
        guard let currentItemId = currentMapId else {
            Logger.gameTable.debug("No current map to update fog of war")
            return
        }
        guard let mapModel = await mapModel(for: currentItemId) else {
            clearBoardImage()
            Logger.gameTable.error("Current item is not a MapModel")
            return
        }
        guard !Task.isCancelled else { return }
        await loadStructureTextures(for: mapModel)
        guard !Task.isCancelled else { return }
        let metadata = mapModel.photoId.flatMap(photoMetadata(for:))
        if Self.photoDiffers(
            photoId: mapModel.photoId,
            metadataVersion: metadata?.version,
            metadataDegrees: metadata?.degrees,
            currentPhotoId: mapModel.photoId,
            currentVersion: currentPhotoVersion,
            currentDegrees: currentMapDegrees
        ) {
            await loadMapPhoto(mapModel: mapModel)
            return
        }
        guard let mapImage = currentMapImage,
              currentPhotoId == mapModel.photoId else {
            guard !showsPhotoLessBoard(for: mapModel) else { return }
            await loadMapPhoto(mapModel: mapModel)
            return
        }

        let signature = renderSignature(
            of: mapModel,
            degrees: currentMapDegrees,
            isGameMaster: renderIsGameMaster
        )
        guard signature != fogSignature else { return }
        guard await renderBoard(image: mapImage, video: currentMapVideo, degrees: currentMapDegrees, mapModel: mapModel) else { return }
        fogSignature = signature
        Logger.gameTable.debug("Fog of war updated - \(mapModel.entries.filter { !$0.isStructure && !$0.isShown }.count, privacy: .public) hidden areas (GM: \(self.isGameMaster, privacy: .public))")
    }

    /// Renders the board off the main actor and applies it unless something newer (another render or
    /// a board clear) started in the meantime. Fog and map-load tasks are independent, so without
    /// the generation check a slow render for an old map could land on top of a newer one.
    private func renderBoard(image: AKImage, video: PhotoVideoSource?, degrees: Double, mapModel: MapModel) async -> Bool {
        boardRenderGeneration += 1
        let generation = boardRenderGeneration
        let applied = await setup.board.updateMap(
            image: image,
            video: video,
            degrees: degrees,
            mapModel: mapModel,
            isGameMaster: renderIsGameMaster,
            viewers: renderViewers(of: mapModel),
            structures: boardStructures(for: mapModel),
            floorTextures: structureTextures.images,
            shouldApply: { [weak self] in self?.boardRenderGeneration == generation }
        )
        if applied {
            setup.board.updateAccessibility(
                gameMasterSummary: isGameMaster
                    ? (mapModel.name, mapModel.entries.filter { !$0.isStructure && !$0.isFill && !$0.isShown }.count, mapModel.entries.count { !$0.isStructure && !$0.isFill })
                    : nil
            )
        }
        return applied
    }

    /// The walls, doors, windows and furniture to stand on the board, each with the picture of its texture when that is loaded.
    private func boardStructures(for mapModel: MapModel) -> [BoardStructure] {
        let canvas = CGSize(width: mapModel.width, height: mapModel.height)
        let infills = MapStructureShape.infills(of: mapModel.entries, forCanvas: canvas)
        // In the flashlight mode of a room map the players' view follows the light instead of the revealed rooms.
        let light: TableStructureLight? = !renderIsGameMaster && mapModel.isFlashlightOn && !mapModel.entries.contains(where: \.isHexGrid)
            ? TableStructureLight(
                lighting: mapModel.lighting, memory: mapModel.flashlight, canvas: canvas,
                meter: MapLighting.meter(pixelsPerMeter: mapModel.pixelsPerMeter, canvas: canvas),
                viewers: renderViewers(of: mapModel)
            )
            : nil
        let allShown = renderIsGameMaster || light != nil
        // The players do not see what stands in a room that is still hidden.
        let hiddenRooms = allShown ? [] : mapModel.entries.filter { $0.isRoom && !$0.isShown }
        // The players do not see the walls, doors and windows of ground they cannot see either: a wall standing alone in the dark
        // would show where the rooms are. A wall between a hidden and a shown room is the shown room's, and stays.
        let hiddenGround = allShown ? [] : mapModel.entries.filter { $0.isFill || ($0.isRoom && !$0.isShown) }
        let shownRooms = mapModel.entries.filter { $0.isRoom && $0.isShown }
        // The two halves of a double door turn on their outer ends.
        let doorHinges = MapDoorShape.hinges(of: mapModel.entries)
        let groundTolerance = MapStructureShape.defaultThickness(forCanvas: canvas) * 1.5
        let step = (light?.meter ?? 1) * 0.5
        let structures = mapModel.entries.filter(\.isStructure).flatMap { entry -> [BoardStructure] in
            let texture = entry.textureId.flatMap { structureTextures.images[$0] }
            if !hiddenGround.isEmpty, TableHiddenStructures.isInHiddenGround(
                entry.coordinates, hidden: hiddenGround, shown: shownRooms, tolerance: groundTolerance
            ) {
                return []
            }
            if entry.isFurniture {
                if let middle = MapFurnitureShape.center(of: entry), hiddenRooms.contains(where: { $0.contains(middle) }) {
                    return []
                }
                // A piece is a few simple solids: the top of a table on its legs, the seat and back of a chair.
                return MapFurnitureShape.parts(of: entry, forCanvas: canvas).map { part in
                    BoardStructure(
                        id: entry.id, coordinates: part.coordinates, height: part.top, base: part.base, textureId: entry.textureId, texture: texture,
                        faceTextureSide: MapStructureShape.textureSide(of: entry.textureId, forCanvas: canvas)
                    )
                }
            }
            // An open door is its leaf swung into the room; the wall above the opening stays (`closing`, below).
            let own = BoardStructure(
                id: entry.id,
                coordinates: MapDoorShape.outline(of: entry, hinge: doorHinges[entry.id] ?? .natural),
                height: MapStructureShape.height(of: entry, forCanvas: canvas),
                base: MapStructureShape.base(of: entry, forCanvas: canvas),
                textureId: entry.textureId,
                texture: texture,
                doorId: entry.roomType == .door ? entry.id : nil,
                isCutaway: true,
                faceTextureSide: MapStructureShape.textureSide(of: entry.textureId, forCanvas: canvas),
                isGlass: entry.roomType == .window
            )
            // The wall around a door or window: above its opening, and below a window's sill.
            // It takes the texture of the wall next to the opening, as high as that wall is; without one, its colour.
            let closing = (infills[entry.id] ?? []).map { piece in
                let wall = piece.wallId.flatMap { id in mapModel.entries.first { $0.id == id } }
                let wallTexture = wall?.textureId.flatMap { structureTextures.images[$0] }
                return BoardStructure(
                    id: entry.id,
                    coordinates: entry.coordinates,
                    height: piece.top,
                    base: piece.base,
                    textureId: wallTexture == nil ? nil : wall?.textureId,
                    texture: wallTexture,
                    isCutaway: true,
                    colorSource: piece.colorSource,
                    faceTextureHeight: wallTexture == nil ? nil : wall.map { MapStructureShape.height(of: $0, forCanvas: canvas) },
                    faceTextureSide: wallTexture == nil ? nil : MapStructureShape.textureSide(of: wall?.textureId, forCanvas: canvas)
                )
            }
            return [own] + closing
        }
        guard let light else { return structures }
        return structures.compactMap { structure in
            guard light.isSeen(structure.coordinates, step: step) else { return nil }
            var lit = structure
            lit.light = light
            return lit
        }
    }

    /// The effective GM/fog flag used for rendering only — real role-gating (`isGameMaster`,
    /// checked everywhere a mutation is permission-gated) stays untouched by the local preview.
    /// Reader and player both preview as fog-limited today; the 3D board has no separate "full view
    /// without GM overlays" render path the way the 2D map's reader mode does.
    var renderIsGameMaster: Bool {
        isGameMaster && displayMode != .player
    }

    /// Whose night vision and darkvision the board shows.
    private func renderViewers(of mapModel: MapModel) -> Set<UUID>? {
        renderIsGameMaster ? nil : mapModel.viewersInDark(controlledBy: playerPinId)
    }

    /// Includes all board inputs, not merely room visibility, so edits to room geometry, map
    /// dimensions, display configuration, photo, and role render.
    private func renderSignature(
        of mapModel: MapModel,
        degrees: Double,
        isGameMaster: Bool
    ) -> Int {
        var hasher = Hasher()
        hasher.combine(mapModel.id)
        hasher.combine(mapModel.photoId)
        hasher.combine(mapModel.width)
        hasher.combine(mapModel.height)
        hasher.combine(degrees)
        hasher.combine(isGameMaster)
        hasher.combine(mapModel.displayConfig)
        hasher.combine(mapModel.terrain)
        // In the flashlight mode the board is dark around the pins, so they are part of its picture.
        hasher.combine(mapModel.flashlight)
        if mapModel.isFlashlightOn {
            hasher.combine(mapModel.walls.map(\.doorState.rawValue))
            for pin in mapModel.mapPins {
                hasher.combine(pin.id)
                hasher.combine(pin.location.x)
                hasher.combine(pin.location.y)
                hasher.combine(pin.isShown)
                hasher.combine(pin.lightMeters)
                hasher.combine(pin.sight)
                hasher.combine(pin.isControlled(by: playerPinId))
            }
        }
        for entry in mapModel.entries {
            hasher.combine(entry.id)
            hasher.combine(entry.coordinates)
            hasher.combine(entry.roomType)
            // A texture that arrives later changes the board, so what is loaded counts too.
            hasher.combine(entry.textureId)
            hasher.combine(entry.standingHeight)
            hasher.combine(entry.standingBase)
            hasher.combine(entry.textureId.map { structureTextures.images[$0] != nil })
            hasher.combine(entry.isShown)
            hasher.combine(entry.focused)
        }
        return hasher.finalize()
    }
}

#endif
