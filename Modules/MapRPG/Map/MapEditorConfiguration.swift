// @copyright André Trettin

import CoreRPG
import SwiftUI

enum MapMode: Equatable, Sendable {
    case edit
    case gameMaster
    case player
    case viewer
}

struct MapEditorConfiguration: Equatable, Sendable {
    init(
        mode: MapMode,
        displayMode: MapDisplayMode,
        isTileEditor: Bool = false,
        playerPinId: UUID? = nil,
        registersGameToolbarSession: Bool = true
    ) {
        self.mode = mode
        self.displayMode = displayMode
        self.isTileEditor = isTileEditor
        self.playerPinId = playerPinId
        self.registersGameToolbarSession = registersGameToolbarSession
    }

    let mode: MapMode
    let displayMode: MapDisplayMode
    let isTileEditor: Bool
    let playerPinId: UUID?
    let registersGameToolbarSession: Bool
}

/// What a tap on a door, a room or a light does in a Co-Master game, where the host's screen shows the players' view and the
/// story's rules decide what opens. The closures belong to the game, which MapRPG does not know.
public struct MapCoMasterActions: Sendable {
    public init(
        door: @escaping @MainActor @Sendable (UUID) -> Void, room: @escaping @MainActor @Sendable (UUID) -> Void,
        light: @escaping @MainActor @Sendable (UUID) -> Void
    ) {
        self.door = door
        self.room = room
        self.light = light
    }

    public let door: @MainActor @Sendable (UUID) -> Void
    public let room: @MainActor @Sendable (UUID) -> Void
    public let light: @MainActor @Sendable (UUID) -> Void
}

struct MapEditorActions {
    init(
        sendMapUpdates: (@MainActor () -> Void)? = nil,
        sendPinUpdate: (@MainActor (UUID) -> Void)? = nil,
        focused: (@MainActor () -> Void)? = nil,
        coMaster: MapCoMasterActions? = nil,
        switchLight: (@MainActor (UUID) -> Void)? = nil
    ) {
        self.sendMapUpdates = sendMapUpdates
        self.sendPinUpdate = sendPinUpdate
        self.focused = focused
        self.coMaster = coMaster
        self.switchLight = switchLight
    }

    /// Set in a Co-Master game: door, room and light taps go here instead of changing the map.
    let coMaster: MapCoMasterActions?

    let sendMapUpdates: (@MainActor () -> Void)?
    let sendPinUpdate: (@MainActor (UUID) -> Void)?
    let focused: (@MainActor () -> Void)?
    /// A player asks the game master to light or put out a light.
    let switchLight: (@MainActor (UUID) -> Void)?
}

@MainActor @Observable
final class MapEditorSelectionStore {
    private(set) var pinId: UUID?
    private(set) var needleId: UUID?

    func selectPin(_ id: UUID?) {
        pinId = id
        if id != nil { needleId = nil }
    }

    func selectNeedle(_ id: UUID?) {
        needleId = id
        if id != nil { pinId = nil }
    }

    func clear() {
        pinId = nil
        needleId = nil
    }
}

@MainActor @Observable
final class MapRoomStore {
    init(mapId: UUID, passiveEntries: [MapEntryModel]) {
        passive = MapEntryViewerModel(mapId: mapId, entries: passiveEntries, tracksNeedles: false)
        active = MapEntryViewerModel(mapId: mapId, entries: [])
    }

    let passive: MapEntryViewerModel
    let active: MapEntryViewerModel

    var needleDrag: MapNeedleInteractionModel { active.needleInteraction }

    func reset(mapId: UUID, passiveEntries: [MapEntryModel]) {
        passive.resetEntries(mapId: mapId, entries: passiveEntries)
        active.resetEntries(mapId: mapId, entries: [])
        active.needleInteraction.dragCoordinate = nil
        active.needleInteraction.dragPointId = nil
    }
}
