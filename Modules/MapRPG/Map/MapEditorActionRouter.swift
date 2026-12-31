// @copyright André Trettin

import CoreRPG
import SwiftUI

enum MapEditorEvent {
    case pin(MapPinInteractionEvent)
    case toggleRoomVisibility(UUID)
    case toggleRoomFocus(UUID)
    /// A long press on a room or hex: opens its map where the spot has one to open, else focuses it.
    case longPressRoom(UUID)
    /// The game master opens or closes a door.
    case toggleDoor(UUID)
    /// A candle, torch, lamp or fire is lit or put out.
    case toggleLight(UUID)
    case toggleHexGrid
    case canvasTap(CGPoint)
    /// The user confirmed a wall found by `+` (a double tap on it): it becomes a wall of the map.
    case confirmPendingWall(UUID)
    /// The user keeps a wall found by `+` and edits it: it becomes a wall of the map, being edited.
    case editPendingWall(UUID)
    /// The user removed a wall found by `+`.
    case removePendingWall(UUID)
    /// A finished Apple Pencil outline, as a room polygon in map (content) coordinates.
    case pencilRoom([CGPoint])
    case needleCoordinatesChanged(UUID)
    /// The editor picked a texture photo for a wall, door or window, or removed it (`nil`).
    case setStructureTexture(entryId: UUID, photoId: UUID?)
    /// The editor made a wall, door or window higher or lower by one step.
    case stepStructureHeight(entryId: UUID, higher: Bool)
    /// The editor deleted a wall, door or window.
    case deleteStructure(UUID)
    /// A piece of furniture was dragged to a new middle, in map coordinates.
    case moveFurniture(entryId: UUID, center: CGPoint)
    /// A piece of furniture was turned by an angle in radians.
    case rotateFurniture(entryId: UUID, radians: Double)
    /// A piece of furniture was made larger or smaller by a factor.
    case scaleFurniture(entryId: UUID, factor: Double)
    /// The editor put a second piece like this one beside it.
    case duplicateFurniture(UUID)
    /// The editor picked a texture photo for the walls or doors picked together, or removed it (`nil`).
    case setStructuresTexture(entryIds: [UUID], photoId: UUID?)
    /// The editor made the walls or doors picked together higher or lower by one step.
    case stepStructuresHeight(entryIds: [UUID], higher: Bool)
    /// The editor deleted the walls or doors picked together.
    case deleteStructures([UUID])
    /// The editor picks all walls or doors (`type`) along a room together.
    case selectStructures(type: MapRoomType, roomId: UUID)
    /// The editor picked a floor texture for a room, or removed it (`nil`).
    case setFloorTexture(entryId: UUID, photoId: UUID?)
    /// The editor deleted a room.
    case deleteRoom(UUID)
    /// The editor opens the sheet of "Generate Room" for a room.
    case beginGeneratingRoom(UUID)
    /// The sheet of "Generate Room" asked to make the room as a room of `kind`; `metersAcross` is the length of its longest side
    /// when the map has no scale.
    case generateRoom(roomId: UUID, kind: MapGeneratorKind, metersAcross: Double?)
    /// The editor deleted the cover tile.
    case deleteCover
    /// The pin photo popover was dismissed by the user (Escape, canvas tap).
    case dismissPinPhoto
}

@MainActor
final class MapEditorActionRouter {
    init(
        session: MapEditorSession,
        editController: EditController,
        mapEditController: MapEditController,
        map: MapModel,
        root: MapRootModel,
        drilldown: MapDrilldownModel? = nil
    ) {
        self.session = session
        self.editController = editController
        self.mapEditController = mapEditController
        self.map = map
        self.root = root
        self.drilldown = drilldown
    }

    private let drilldown: MapDrilldownModel?

    private unowned let session: MapEditorSession
    private let editController: EditController
    private let mapEditController: MapEditController
    private let map: MapModel
    private let root: MapRootModel

    /// A retained MapEditor can survive replacement of the live game map with
    /// another model that has the same id. Editor actions intentionally keep
    /// using their working source map, while game actions must resolve the
    /// controller's current model at the moment the interaction commits.
    private var interactionMap: MapModel {
        switch session.mapMode {
        case .gameMaster, .player:
            root.gameController.gameItem(for: session.mapId)
        case .edit, .viewer:
            map
        }
    }

    func handle(_ event: MapEditorEvent) {
        switch event {
        case let .pin(event):
            handlePin(event)
        case let .toggleRoomVisibility(entryId):
            toggleRoomVisibility(entryId)
        case let .toggleRoomFocus(entryId):
            toggleRoomFocus(entryId)
        case let .longPressRoom(entryId):
            longPressRoom(entryId)
        case let .toggleDoor(entryId):
            toggleDoor(entryId)
        case let .toggleLight(entryId):
            toggleLight(entryId)
        case .toggleHexGrid:
            toggleHexGrid()
        case let .canvasTap(location):
            handleCanvasTap(at: location)
        case let .confirmPendingWall(id):
            session.clearSelections()
            mapEditController.confirmPendingWall(id, edit: false, editorModel: session)
        case let .editPendingWall(id):
            session.clearSelections()
            mapEditController.confirmPendingWall(id, edit: true, editorModel: session)
        case let .removePendingWall(id):
            session.clearSelections()
            mapEditController.removePendingWall(id, editorModel: session)
        case let .pencilRoom(polygon):
            guard session.canEditRoomOutline, !session.configuration.isTileEditor else { return }
            session.clearSelections()
            mapEditController.applyPencilRoom(polygon, editorModel: session)
        case let .needleCoordinatesChanged(entryId):
            handleNeedleCoordinatesChanged(entryId: entryId)
        case let .setStructureTexture(entryId, photoId):
            guard session.mapMode == .edit else { return }
            mapEditController.setStructureTexture(photoId, entryId: entryId, editorModel: session)
        case let .stepStructureHeight(entryId, higher):
            guard session.mapMode == .edit else { return }
            mapEditController.stepStructureHeight(higher: higher, entryId: entryId, editorModel: session)
        case let .deleteStructure(entryId):
            guard session.mapMode == .edit else { return }
            mapEditController.deleteStructure(entryId: entryId, editorModel: session)
        case let .moveFurniture(entryId, center):
            mapEditController.moveFurniture(entryId: entryId, to: center, editorModel: session)
        case let .rotateFurniture(entryId, radians):
            mapEditController.rotateFurniture(entryId: entryId, by: radians, editorModel: session)
        case let .scaleFurniture(entryId, factor):
            mapEditController.scaleFurniture(entryId: entryId, by: factor, editorModel: session)
        case let .duplicateFurniture(entryId):
            mapEditController.duplicateFurniture(entryId: entryId, editorModel: session)
        case let .setStructuresTexture(entryIds, photoId):
            guard session.mapMode == .edit else { return }
            mapEditController.setStructureTexture(photoId, entryIds: entryIds, editorModel: session)
        case let .stepStructuresHeight(entryIds, higher):
            guard session.mapMode == .edit else { return }
            mapEditController.stepStructureHeight(higher: higher, entryIds: entryIds, editorModel: session)
        case let .deleteStructures(entryIds):
            guard session.mapMode == .edit else { return }
            mapEditController.deleteStructures(entryIds: entryIds, editorModel: session)
        case let .selectStructures(type, roomId):
            guard session.mapMode == .edit else { return }
            mapEditController.selectStructures(of: type, alongRoom: roomId, editorModel: session)
        case let .setFloorTexture(entryId, photoId):
            guard session.mapMode == .edit else { return }
            mapEditController.setFloorTexture(photoId, entryId: entryId, editorModel: session)
        case let .deleteRoom(entryId):
            guard session.mapMode == .edit else { return }
            mapEditController.deleteRoom(entryId: entryId, editorModel: session)
        case let .beginGeneratingRoom(entryId):
            guard session.mapMode == .edit else { return }
            mapEditController.beginGeneratingRoom(entryId: entryId, editorModel: session)
        case let .generateRoom(roomId, kind, metersAcross):
            guard session.mapMode == .edit, !session.roomGeneration.isWorking else { return }
            session.roomGeneration.startWork()
            let model = session.roomGeneration
            let controller = mapEditController
            let editorModel = session
            model.task = Task {
                let verdict = await controller.generateRoom(entryId: roomId, kind: kind, metersAcross: metersAcross, editorModel: editorModel)
                guard !Task.isCancelled else { return }
                model.finish(verdict)
            }
        case .deleteCover:
            guard session.mapMode == .edit else { return }
            mapEditController.deleteCover(editorModel: session)
        case .dismissPinPhoto:
            dismissPinPhoto()
        }
    }

    /// Closes the photo popover. When the game master closes a photo they have shown to the
    /// players, it closes for everyone: the shared flag is turned off and broadcast.
    private func dismissPinPhoto() {
        guard let pinId = session.pins.photoPinId else { return }
        session.pins.setPhotoPinId(nil)
        guard MapPinPhotoSharing.dismissEndsSharing(
            of: session.pins.pinPointer(for: pinId),
            isGameMaster: session.mapMode == .gameMaster
        ) else { return }
        setSharedPinPhoto(pinId: pinId, shown: false)
    }

    /// Sends the photo flag change as a map state: the flag is set on one pin and cleared on all
    /// others, so every pin is synchronized back, not just this one. The players merge the state
    /// and open or close their popover.
    private func setSharedPinPhoto(pinId: UUID, shown: Bool) {
        guard session.mapMode == .gameMaster,
              root.gameController.setPinPhotoShown(itemId: session.mapId, pinId: pinId, shown: shown) else { return }
        let liveMap = interactionMap
        session.pins.mapPins = MapPinPlacement.displayPins(liveMap.mapPins, in: liveMap, pinScale: session.pinScale)
        session.broadcastMapEdit()
    }

    private func handleCanvasTap(at location: CGPoint) {
        dismissPinPhoto()
        session.clearSelections()

        if session.configuration.isTileEditor {
            let coordinate = session.contentPoint(fromViewport: location)
            mapEditController.addTileCoordinate(coordinate, editorModel: session)
        } else if session.mapMode == .edit {
            // The player display mode previews the players' view: no new outline points.
            guard session.canEditRoomOutline else { return }
            // A wall that `+` found has the first tap, also while an entry is being edited: its menu opens.
            if let pendingId = session.pendingWallId(atViewport: location) {
                session.wallSuggestions.select(pendingId, at: session.contentPoint(fromViewport: location))
                return
            }
            // With no entry being edited, a tap on a wall, door or window picks it to be edited instead of drawing a point.
            // With one, the tap places its next point, whatever the type.
            // While furniture is drawn a tap picks a piece or places one: it never adds a corner.
            if session.drawingType == .furniture {
                mapEditController.furnitureTap(atViewport: location, editorModel: session)
                return
            }
            // A map tile is dragged open; a tap adds no corner.
            if session.drawingType == .tile { return }
            if mapEditController.selectStructure(atViewport: location, editorModel: session) { return }
            if mapEditController.selectCover(atViewport: location, editorModel: session) { return }
            mapEditController.releaseAction(
                at: location,
                map: map,
                editorModel: session,
                hasEditableEntry: !session.editEntries.entries.isEmpty
            )
        } else if session.mapMode != .viewer {
            session.updatePointer(location: location, map: interactionMap)
        }
    }

    private func toggleHexGrid() {
        guard session.mapMode == .gameMaster else { return }
        let liveMap = interactionMap
        _ = editController.toggleHexMap(for: liveMap)
        session.hexScale = liveMap.hexMapScale
        session.resetEntries(newEntries: liveMap.entries, map: liveMap, appliesFocus: false)
        Self.shareStructureEdit(of: session.mapId, root: root, session: session)
    }

    /// A structural edit (the hex grid) goes out as a content update before the next map state,
    /// like the 3D table's `broadcastMapContentEdit`: marked unshared, then sent now unless
    /// sharing is paused. Nothing was sent or marked, so players never got the grid and later
    /// map states named cells they lacked. See CODE_AUDIT_31 §5.20.
    static func shareStructureEdit(of mapId: UUID, root: MapRootModel, session: MapEditorSession) {
        root.rootModel.mapsWithUnsharedStructure.insert(mapId)
        session.broadcastMapEdit()
    }

    /// A long press on a room or hex: a hex, village or house opens its map; everything else is focused.
    private func longPressRoom(_ entryId: UUID) {
        let source: MapModel? = switch session.mapMode {
        case .edit: session.workingCopy ?? map
        // A Co-Master game decides what opens.
        case .gameMaster where session.actions.coMaster == nil: interactionMap
        case .gameMaster, .player, .viewer: nil
        }
        // A long press on a map tile is the tile's: `MapTilePressModifier` answers it.
        if let drilldown, session.pressedTile(of: drilldown) != nil { return }
        if let drilldown, let source,
           drilldown.longPressed(entryId, of: source, focus: { [weak self] in
               self?.toggleRoomFocus(entryId, animated: false)
           }) { return }
        toggleRoomFocus(entryId)
    }

    private func toggleRoomVisibility(_ entryId: UUID) {
        switch session.mapMode {
        case .edit:
            guard mapEditController.toggleRoomVisibility(
                entryId: entryId,
                editorModel: session
            ), let workingCopy = session.workingCopy else { return }
            synchronizeRooms(from: workingCopy)

        case .gameMaster:
            // A Co-Master game decides what opens: the story's rules, not a free toggle.
            if let coMaster = session.actions.coMaster {
                coMaster.room(entryId)
                return
            }
            // Mutate the controller's current live map so the payload cannot
            // be built from a stale MapEditor reference, then broadcast
            // exactly one mapState — unless sharing is paused, like the 3D
            // table; turning sharing back on sends the full state.
            guard root.gameController.toggleRoom(
                itemId: session.mapId,
                roomId: entryId
            ) else { return }
            let liveMap = root.gameController.gameItem(for: session.mapId)
            synchronizeRooms(from: liveMap)
            session.broadcastMapEdit()

        case .player, .viewer:
            break
        }
    }

    /// Opens or closes a door of the live game map, and sends the map to the players. Only the game master does it.
    private func toggleDoor(_ entryId: UUID) {
        if session.mapMode == .gameMaster, let coMaster = session.actions.coMaster {
            coMaster.door(entryId)
            return
        }
        guard session.mapMode == .gameMaster,
              root.gameController.toggleDoor(itemId: session.mapId, doorId: entryId) else { return }
        session.updateStructures(from: root.gameController.gameItem(for: session.mapId).entries)
        session.broadcastMapEdit()
    }

    /// Lights or puts out a light: in the editor as a change of the map, in a game at once for the game master and by asking
    /// them for a player.
    private func toggleLight(_ entryId: UUID) {
        switch session.mapMode {
        case .edit:
            mapEditController.toggleLight(entryId: entryId, editorModel: session)
        case .gameMaster:
            if let coMaster = session.actions.coMaster {
                coMaster.light(entryId)
                return
            }
            guard root.gameController.toggleLight(itemId: session.mapId, entryId: entryId) else { return }
            session.updateStructures(from: root.gameController.gameItem(for: session.mapId).entries)
            session.broadcastMapEdit()
        case .player:
            session.actions.switchLight?(entryId)
        case .viewer:
            break
        }
    }

    private func synchronizeRooms(from source: MapModel) {
        // First-wins, not a trapping `uniqueKeysWithValues`: a peer or imported map can carry
        // two entries with one id. See CODE_AUDIT_21 §6.8.
        let updatedById = Dictionary(source.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in session.entries.entries {
            guard let updated = updatedById[entry.id] else { continue }
            session.entries.setEntry(entry: updated)
        }
    }

    /// `animated` is off for the dialog's "Focus": an animation started while the dialog closes is never drawn.
    private func toggleRoomFocus(_ entryId: UUID, animated: Bool = true) {
        switch session.mapMode {
        case .edit:
            guard let entry = session.entries.entries.first(where: { $0.id == entryId }) else { return }
            let shouldFocus = !entry.focused
            for var candidate in session.entries.entries {
                candidate.focused = shouldFocus && candidate.id == entryId
                session.entries.setEntry(entry: candidate)
            }
            session.focusId = shouldFocus ? entryId : nil
            session.focusedMap(animated: animated)

            guard mapEditController.toggleRoomFocus(
                entryId: entryId,
                editorModel: session
            ), let workingCopy = session.workingCopy else { return }
            synchronizeRooms(from: workingCopy)

        case .gameMaster:
            // In a Co-Master game the party's room is focused by the story.
            guard session.actions.coMaster == nil else { return }
            // Focus is authoritative shared game state. Resolve the current
            // live map through GameController instead of mutating the map
            // captured when this router was installed; retained views can
            // otherwise publish a payload whose focus was never changed.
            guard root.gameController.toggleRoomFocus(
                itemId: session.mapId,
                roomId: entryId
            ) else { return }
            let liveMap = root.gameController.gameItem(for: session.mapId)
            synchronizeRooms(from: liveMap)
            session.focusId = liveMap.entries.first(where: \.focused)?.id
            session.focusedMap(animated: animated)
            session.broadcastFocusEdit()

        case .player, .viewer:
            // Room focus is a master-to-player viewport command. Players may
            // send their own pin state, but never room/mapState mutations.
            break
        }
    }

    private func handleNeedleCoordinatesChanged(entryId: UUID) {
        guard session.mapMode == .edit else { return }
        mapEditController.commitEntryCoordinates(
            entryId: entryId,
            editorModel: session
        )
    }

    private func handlePin(_ event: MapPinInteractionEvent) {
        switch event {
        case let .tap(pin, isPointer):
            handlePinSingleTap(pinId: pin.id, isPointer: isPointer)
        case .longPress:
            // Menu presentation is local view state owned by MapPinViewModel.
            break
        case let .doubleTap(pin, isPointer):
            handlePinDoubleTap(pinId: pin.id, isPointer: isPointer)
        case .beginMove:
            break
        case let .move(pin, isPointer):
            handlePinMove(pin, isPointer: isPointer)
        case let .action(type, pin, isPointer, context):
            handlePinAction(type, pin: pin, isPointer: isPointer, context: context)
        case let .setting(setting, pin, isPointer, context):
            handlePinSetting(setting, pin: pin, isPointer: isPointer, context: context)
        }
    }

    private func handlePinSingleTap(pinId: UUID, isPointer: Bool) {
        guard !isPointer else { return }
        switch session.mapMode {
        case .gameMaster:
            let addedCombatant = performGameMasterMutation(pinId: pinId) {
                root.gameController.addBattleCombatant(
                    itemId: session.mapId,
                    pinId: pinId
                )
            }
            guard !addedCombatant else { return }
            // Battle prep didn't consume the tap — a master's tap opens/closes
            // the local pin action menu instead of highlighting (that stays
            // player-only, below). Reuses the existing menu-toggle logic
            // (`MapPinViewModel.handleLongPress`, still driven by VoiceOver's
            // "Open Pin Actions" custom action too) now that long press is no
            // longer wired to a gesture.
            session.pins.pinNode(for: pinId)?.handleLongPress(context: .gameMaster)
        case .player:
            performPlayerMutation(pinId: pinId) {
                root.gameController.toggleHighlightPin(itemId: session.mapId, pinId: pinId, isGameMaster: false)
            }
        case .edit, .viewer:
            break
        }
    }

    private func handlePinDoubleTap(pinId: UUID, isPointer: Bool) {
        if isPointer {
            if session.mapMode == .edit {
                mapEditController.togglePinVisibility(pinId: pinId, editorModel: session)
            } else if session.mapMode == .gameMaster {
                togglePointerVisibility(pinId: pinId)
            }
            return
        }

        switch session.mapMode {
        case .edit:
            mapEditController.togglePinVisibility(pinId: pinId, editorModel: session)
        case .gameMaster:
            // The game master's photo is shown to everyone: the map state carries it, and
            // clears the photo of any other pin. A hidden pin's photo stays on this device.
            handlePinPhotoDoubleTap(pinId: pinId, isGameMaster: true)
        case .player:
            // Players only see the photos of pins that are on the map for them.
            handlePinPhotoDoubleTap(pinId: pinId, isGameMaster: false)
        case .viewer:
            break
        }
    }

    /// A double tap on a pin opens or closes its photo; the rules are `MapPinPhotoSharing.doubleTap`.
    private func handlePinPhotoDoubleTap(pinId: UUID, isGameMaster: Bool) {
        guard let pin = session.pins.pinPointer(for: pinId),
              let tap = MapPinPhotoSharing.doubleTap(
                  on: pin,
                  isGameMaster: isGameMaster,
                  isPopoverOpen: session.pins.photoPinId == pinId,
                  isVisibleToPlayers: interactionMap.isPinVisibleToPlayers(pin)
              ) else { return }
        if let shared = tap.sharedFlag {
            setSharedPinPhoto(pinId: pinId, shown: shared)
        }
        session.pins.setPhotoPinId(tap.showsPopover ? pinId : nil)
    }

    private func handlePinMove(_ pin: MapPinModel, isPointer: Bool) {
        if isPointer {
            session.updatePointer(
                location: pin.location,
                map: interactionMap,
                withOutRelocation: true
            )
        } else if session.mapMode == .edit {
            mapEditController.updatePinMove(pin: pin, editorModel: session)
        } else if session.mapMode == .gameMaster {
            performGameMasterMutation(pinId: pin.id) {
                root.gameController.movePin(
                    itemId: session.mapId,
                    pinId: pin.id,
                    location: pin.location
                )
            }
        } else if session.mapMode == .player,
                  interactionMap.mapPins.first(where: { $0.id == pin.id })?.isControlled(by: session.playerPinId) == true {
            performPlayerMutation(pinId: pin.id) {
                root.gameController.movePin(
                    itemId: session.mapId,
                    pinId: pin.id,
                    location: pin.location
                )
            }
        }
    }

    /// The editor's pin already has what was picked and only records it; in a game the game's map takes it.
    private func handlePinSetting(
        _ setting: MapPinSetting,
        pin: MapPinModel,
        isPointer: Bool,
        context: MapPinActionContext
    ) {
        guard !isPointer else { return }
        switch context {
        case .editor:
            mapEditController.commitPinMutation(editorModel: session)
        case .gameMaster:
            performGameMasterMutation(pinId: pin.id) {
                root.gameController.setPin(setting, itemId: session.mapId, pinId: pin.id)
            }
        case .none:
            break
        }
    }

    private func handlePinAction(
        _ type: MapPinButtonType,
        pin: MapPinModel,
        isPointer: Bool,
        context: MapPinActionContext
    ) {
        guard !isPointer else { return }
        if context == .editor {
            // A hidden pin's character stays out of the room text players read.
            // See CODE_AUDIT_23 §5.11.
            if type == .character, pin.isShown, let characterId = pin.characterId {
                mapEditController.appendCharacterLinks(
                    [characterId],
                    to: session.entry(for: pin.location, in: map)?.id,
                    editorModel: session
                )
            }
            mapEditController.commitPinMutation(editorModel: session)
            return
        }
        guard context == .gameMaster else { return }

        switch type {
        case .dead:
            performGameMasterMutation(pinId: pin.id) {
                root.gameController.toggleDeadPin(itemId: session.mapId, pinId: pin.id)
            }
        case .visibility:
            performGameMasterMutation(pinId: pin.id) {
                root.gameController.togglePin(itemId: session.mapId, pinId: pin.id)
            }
        case .highlight:
            performGameMasterMutation(pinId: pin.id) {
                root.gameController.toggleHighlightPin(itemId: session.mapId, pinId: pin.id, isGameMaster: true)
            }
        case .battle:
            performGameMasterMutation(pinId: pin.id) {
                root.gameController.joinBattle(
                    itemId: session.mapId,
                    pinId: pin.id
                )
            }
        case .remove, .copy, .photo, .character, .resize, .light, .sight:
            // Editor actions, and the menus, which send a `MapPinSetting` instead.
            break
        }
    }

    private func performPlayerMutation(pinId: UUID, mutation: () -> Bool) {
        guard session.mapMode == .player,
              session.pins.pinPointer(for: pinId)?.isShown == true,
              mutation() else { return }
        synchronizePinFromMap(pinId: pinId)
        session.actions.sendPinUpdate?(pinId)
    }

    @discardableResult
    private func performGameMasterMutation(pinId: UUID, mutation: () -> Bool) -> Bool {
        guard session.mapMode == .gameMaster, mutation() else { return false }
        synchronizePinFromMap(pinId: pinId)
        session.broadcastMapEdit()
        return true
    }

    private func synchronizePinFromMap(pinId: UUID) {
        let map = interactionMap
        guard let updatedPin = map.mapPins.first(where: { $0.id == pinId }) else { return }
        session.pins.setPinPointer(updatedPin: updatedPin)
        // A party pin moved every player pin.
        guard updatedPin.isPlayer, map.isPartyGrouped else { return }
        for pin in map.mapPins where pin.isPlayer && pin.id != pinId {
            session.pins.setPinPointer(updatedPin: pin)
        }
    }

    private func togglePointerVisibility(pinId: UUID) {
        let currentMap = interactionMap
        guard currentMap.pointer.id == pinId,
              root.gameController.togglePointer(itemId: session.mapId) else { return }
        session.pins.setPinPointer(updatedPin: currentMap.pointer)
        session.broadcastMapEdit()
    }
}
