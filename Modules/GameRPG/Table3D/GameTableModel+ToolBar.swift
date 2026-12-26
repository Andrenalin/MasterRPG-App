// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import PhotoRPG
import RealityKit
import SwiftUI
import os.log

#if os(visionOS)
import DiceRPG
import TabletopKit
#endif

extension GameTableModel {
    // MARK: - GameToolBarSession

    /// Reflects the pointer pawn's real visibility rather than tracking a
    /// separate armed/disarmed flag — the 3D table has no mouse-follow
    /// concept the way the 2D map does, so "pointing" and "pointer visible"
    /// are the same thing here. `GameToolBar.togglePointingMode()` mutates
    /// the pointer directly through `MapRootModel`; this just reports the
    /// result, so the setter is a no-op.
    var isPointing: Bool {
        get { pointer?.isShown ?? false }
        set {}
    }

    var pinScale: CGFloat {
        get { currentMapModel()?.pinScale ?? 1 }
        set {
            currentMapModel()?.pinScale = newValue
            // Token sizes derive from `pinScale` in `syncPins`, and nothing else observes it.
            syncPawnsWithMapPins()
        }
    }

    var hexScale: Double {
        get { pendingHexScale ?? currentMapModel()?.hexMapScale ?? 0 }
        set { pendingHexScale = newValue }
    }

    /// Applies the scale the slider was released at. On a hex map the grid is rebuilt for it,
    /// with the revealed area kept; the scale alone used to be stored and the grid stayed as it
    /// was. See CODE_AUDIT_21 §5.19.
    func commitHexScale() {
        guard let scale = pendingHexScale else { return }
        pendingHexScale = nil
        guard let map = currentMapModel(), scale != map.hexMapScale else { return }
        guard isHexMap else {
            map.hexMapScale = scale
            return
        }
        // Game-master only, like `toggleHexMap()`.
        guard isGameMaster, scale != 0, let mapId = currentMapId else { return }
        mapRoot.rescaleHexMap(itemId: mapId, scale: scale)
        replaceFogOfWarTask()
        syncPawnsWithMapPins(sendsDerivedPinData: false)
        broadcastMapContentEdit(for: mapId)
    }

    var isHexMap: Bool {
        rooms.contains(where: \.isHexGrid)
    }

    var canReshare: Bool {
        lastPinScale != pinScale
            || lastHexScale != hexScale
            || lastIsHexMap != isHexMap
    }

    func resetReshare() {
        lastPinScale = pinScale
        lastHexScale = hexScale
        lastIsHexMap = isHexMap
    }

    /// Toggles the hex overlay grid via the same `EditController` grid
    /// generation the 2D map editor uses (exposed publicly for this by
    /// `MapRootModel.toggleHexMap(itemId:)`), then re-syncs the board so the
    /// grid appears immediately.
    func toggleHexMap() {
        // Game-master only, like the sibling toolbar actions: a player must never edit its own
        // game copy of the map. See CODE_AUDIT_18 §5.19.
        guard isGameMaster, let mapId = currentMapId else { return }
        _ = mapRoot.toggleHexMap(itemId: mapId)
        // Re-render the board: it draws every entry, including the hex grid, which otherwise
        // stayed stale until an unrelated fog change. See CODE_AUDIT_17 §5.24.
        replaceFogOfWarTask()
        // The content update below ends with the map state.
        syncPawnsWithMapPins(sendsDerivedPinData: false)
        // The new/removed hex entries go out as a structural content update before the map
        // state. See CODE_AUDIT_18 §5.19.
        broadcastMapContentEdit(for: mapId)
    }

    /// The table draws what it is told to: the dark and the pins again. The toolbar sends the map right after.
    func lightingChanged() {
        replaceFogOfWarTask()
        syncPawnsWithMapPins(sendsDerivedPinData: false)
    }

    func sendMapUpdates() {
        guard let mapId = currentMapId else { return }
        // A structural edit made while sharing was paused was never sent. See CODE_AUDIT_19 §3.12.
        if mapRoot.rootModel.mapsWithUnsharedStructure.remove(mapId) != nil {
            sendMapContent(for: mapId, force: true)
        } else {
            broadcastMapState(for: mapId)
        }
    }

    /// The map the game master can open others from at this table; `nil` for a player, a Solo Game's host, a preview and an
    /// external display.
    var drilldownMap: MapModel? {
        guard showsMasterTools, !isPreview else { return nil }
        return currentMapModel()
    }

    /// Game-master room action used by every tabletop platform.
    func toggleRoomVisibility(_ roomId: UUID) async {
        if let previewLink {
            // The editor shows or hides the room, or offers the place's map; the table draws the result.
            guard previewLink.doubleTapEntry(roomId) else { return }
            await refreshPreview()
            return
        }
        // A Solo Game decides what opens: the story's rules, not a free toggle.
        if let solo {
            solo.room(roomId)
            return
        }
        guard isGameMaster else { return }
        // A shown village, area or house offers its map; hiding it stays in the dialog.
        if let map = currentMapModel(),
           drilldown.doubleTapped(roomId, of: map, hide: { [weak self] in
               Task { await self?.showOrHideRoom(roomId) }
           }) {
            return
        }
        await showOrHideRoom(roomId)
    }

    private func showOrHideRoom(_ roomId: UUID) async {
        guard isGameMaster, let mapId = currentMapId,
              mapRoot.mapGameControllable.toggleRoom(itemId: mapId, roomId: roomId) else { return }
        await replaceFogOfWarTask().value
        // Not skipped when cancelled: the view cancels a pending request when it disappears,
        // and the edit is already made. A superseded request broadcasts the current state
        // too, which is harmless. See CODE_AUDIT_29 §3.8.
        syncPawnsAndBroadcastMapEdit(for: mapId)
    }

    /// Game-master door action used by every tabletop platform: opens a closed door and closes an open one. The map is
    /// rendered again and sent to the players like after a room is revealed.
    func toggleDoor(_ doorId: UUID) async {
        if let previewLink {
            // An open door is a shown entry, which the editor toggles like a room.
            guard previewLink.toggleEntry(doorId) else { return }
            await refreshPreview()
            return
        }
        if let solo {
            solo.door(doorId)
            return
        }
        guard isGameMaster, let mapId = currentMapId,
              mapRoot.mapGameControllable.toggleDoor(itemId: mapId, doorId: doorId) else { return }
        await replaceFogOfWarTask().value
        // The door's touch volume follows its leaf, and light now passes or stops.
        syncPawnsAndBroadcastMapEdit(for: mapId)
    }

    /// Toggles the same "focused" flag the 2D map's room long-press uses to
    /// zoom its own viewport to a room — keeping a concurrently open 2D map
    /// view in sync. Unlike the 2D map, the 3D board never crops/zooms into
    /// the focused room itself; it re-renders its fixed-size texture with
    /// just a red highlight border marking that room instead (see
    /// `boardFocusRect`).
    func toggleRoomFocus(_ roomId: UUID) async {
        if let previewLink {
            guard previewLink.toggleRoomFocus(roomId) else { return }
            await refreshPreview()
            return
        }
        // In a Solo Game the party's room is focused by the story.
        guard solo == nil, isGameMaster, let mapId = currentMapId,
              mapRoot.mapGameControllable.toggleRoomFocus(itemId: mapId, roomId: roomId) else { return }
        await replaceFogOfWarTask().value
        // Not skipped when cancelled: the view cancels a pending request when it disappears,
        // and the edit is already made. A superseded request broadcasts the current state
        // too, which is harmless. See CODE_AUDIT_29 §3.8.
        syncPawnsAndBroadcastMapEdit(for: mapId)
    }
}

/// Lets the 3D table host the exact same `GameToolBar` (and its button
/// actions) as the 2D map — see `GameToolBarSession` for what this promises.
extension GameTableModel: GameToolBarSession {}

#endif
