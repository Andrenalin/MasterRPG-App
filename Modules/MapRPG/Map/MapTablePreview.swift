// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Builds the 3D table view the map editor shows for its 3D preview. GameRPG owns the table and
/// depends on this module, so the app wires the builder in (`MapRootModel.tablePreviewBuilder`)
/// instead of the editor importing it. Only iOS and macOS have a table that shows a map without
/// a running game.
public struct MapTablePreviewBuilder {
    /// The 3D view of the map the editor edits. The view reads the map through `link` and acts on
    /// it the way the game master does at a game: rooms, doors and pins.
    public let makeView: @MainActor (_ link: MapTablePreviewLink) -> AnyView

    public init(makeView: @escaping @MainActor (_ link: MapTablePreviewLink) -> AnyView) {
        self.makeView = makeView
    }
}

/// The live connection between the map editor and its 3D table.
///
/// The table shows the editor's working copy, not a snapshot. What the game master does on the
/// table (show or hide a room, open a door, move a pin) goes through the editor's own mutations,
/// so it lands in the working copy, in the undo history and in the 2D canvas. What happens in
/// 2D (any recorded edit, undo, redo) bumps `revision`, which the table watches to draw itself
/// again. Nothing here reaches the game, the network or the stored map.
@MainActor @Observable
public final class MapTablePreviewLink {
    /// Changes with every edit the editor records. The table draws the map again when it does.
    public private(set) var revision = 0

    @ObservationIgnored private weak var session: MapEditorSession?
    @ObservationIgnored private var controller: MapEditController?
    @ObservationIgnored private weak var drilldown: MapDrilldownModel?

    init() {}

    func attach(session: MapEditorSession, controller: MapEditController, drilldown: MapDrilldownModel? = nil) {
        self.session = session
        self.controller = controller
        self.drilldown = drilldown
    }

    func noteChange() {
        revision &+= 1
    }

    /// The id of the map the editor edits.
    public var mapId: UUID? { session?.mapId }

    /// The editor's working copy, as of the last recorded edit. The table only reads it; every
    /// change goes through the actions below.
    public var map: MapModel? { session?.workingCopy }

    /// How the editor shows the map: the table follows it as its lens.
    public var displayMode: MapDisplayMode { session?.displayMode ?? .master }

    // MARK: - Rooms

    /// Shows or hides a room, or opens or closes a door (an open door is a shown one).
    @discardableResult
    public func toggleEntry(_ entryId: UUID) -> Bool {
        guard let session, let controller else { return false }
        return controller.toggleRoomVisibility(entryId: entryId, editorModel: session)
    }

    /// A double tap on a room, as on the 2D canvas: a shown village or house offers its map, everything else is shown or
    /// hidden.
    public func doubleTapEntry(_ entryId: UUID) -> Bool {
        guard let session, controller != nil else { return false }
        session.route(.toggleRoomVisibility(entryId))
        return true
    }

    /// Lights a candle, torch, lamp or fire of the map, or puts it out.
    @discardableResult
    public func toggleLight(_ entryId: UUID) -> Bool {
        guard let session, let controller else { return false }
        return controller.toggleLight(entryId: entryId, editorModel: session)
    }

    /// Focuses a room, or ends its focus when it is focused already.
    @discardableResult
    public func toggleRoomFocus(_ roomId: UUID) -> Bool {
        guard let session, let controller else { return false }
        return controller.toggleRoomFocus(entryId: roomId, editorModel: session)
    }

    // MARK: - Map tiles

    /// The names of the map tiles; the players' view has none.
    ///
    /// - Parameter canvasSize: the size of the map in map units.
    public func tileLabels(canvasSize: CGSize) -> [MapTileLabel] {
        guard let map, let drilldown, displayMode != .player else { return [] }
        return drilldown.tileLabels(of: map, canvasSize: canvasSize)
    }

    /// Opens the map of a tile in the editor, or offers to make or choose one.
    public func openTile(_ id: UUID) async {
        guard let map, let drilldown else { return }
        await drilldown.tileTapped(id, on: map)
    }

    // MARK: - Pins

    /// Puts a pin at a place of the map.
    @discardableResult
    public func movePin(_ pinId: UUID, to location: CGPoint) -> Bool {
        guard let session, let controller else { return false }
        return controller.movePin(pinId: pinId, to: location, editorModel: session)
    }

    /// Shows a hidden pin to the players, or hides it.
    @discardableResult
    public func togglePinVisibility(_ pinId: UUID) -> Bool {
        guard let session, let controller else { return false }
        return controller.togglePinVisibility(pinId: pinId, editorModel: session)
    }

    /// Marks a pin dead, or alive again.
    @discardableResult
    public func toggleDeadPin(_ pinId: UUID) -> Bool {
        guard let session, let controller else { return false }
        return controller.toggleDeadPin(pinId: pinId, editorModel: session)
    }

    /// Gives a pin what was picked in its menu.
    @discardableResult
    public func setPin(_ setting: MapPinSetting, pinId: UUID) -> Bool {
        guard let session, let controller else { return false }
        return controller.setPin(setting, pinId: pinId, editorModel: session)
    }

    /// Adds the characters and photos dropped on the table as pins at `location`.
    @discardableResult
    public func dropPins(_ items: [ItemRowModel], at location: CGPoint) -> Bool {
        guard let session, let controller, let map = session.workingCopy, !items.isEmpty else { return false }
        controller.dropPins(at: location, in: map, monsters: items, editorModel: session)
        return true
    }
}

#if os(visionOS)
/// What the map editor's 3D preview window shows on visionOS: the link to the editor session
/// that is open. The window is a scene of its own, so the editor hands the link over through the
/// map root.
@MainActor @Observable
public final class MapTablePreviewModel {
    /// The editor's link; the window shows the map through it.
    public private(set) var link: MapTablePreviewLink?
    /// Changes with every time the window is asked for, so a window that is already open builds
    /// a new table.
    public private(set) var revision = UUID()

    public init() {}

    func show(link: MapTablePreviewLink) {
        self.link = link
        revision = UUID()
    }

    func clear() {
        link = nil
    }
}
#endif

extension MapEditController {
    /// Switches the editor between the 2D canvas and the 3D table. The table shows the working
    /// copy itself and acts on it, so what is done in 3D is done in the editor, and the other way
    /// round (`MapTablePreviewLink`).
    @MainActor
    func toggleTablePreview(editorModel: MapEditorSession) {
        if editorModel.isTablePreview {
            editorModel.isTablePreview = false
            return
        }
        guard editorModel.workingCopy != nil else { return }
        // The pencil toggle must not stay armed under the 3D view.
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        // The table reads the working copy: bring it up to date with the canvas first.
        synchronizeWorkingCopy(editorModel: editorModel)
        editorModel.tableLink.noteChange()
        editorModel.isTablePreview = true
    }

#if os(visionOS)
    /// Opens the 3D preview window, or closes it when it is open. The 2D editor stays where it is
    /// and keeps working next to the window: both show the same working copy, and an edit in
    /// either appears in the other.
    @MainActor
    func toggleTablePreviewWindow(
        editorModel: MapEditorSession,
        preview: MapTablePreviewModel,
        scenesManager: ScenesManager
    ) {
        if scenesManager.getSceneState(for: .mapTablePreview).isPresentedInGameMenu {
            scenesManager.dismissWindow(.mapTablePreview)
            preview.clear()
            return
        }
        guard editorModel.workingCopy != nil else { return }
        synchronizeWorkingCopy(editorModel: editorModel)
        editorModel.tableLink.noteChange()
        preview.show(link: editorModel.tableLink)
        scenesManager.openWindow(.mapTablePreview)
    }
#endif
}
