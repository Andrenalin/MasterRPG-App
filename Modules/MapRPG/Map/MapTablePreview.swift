// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Builds the 3D table view the map editor shows for its 3D preview. GameRPG owns the table and
/// depends on this module, so the app wires the builder in (`MapRootModel.tablePreviewBuilder`)
/// instead of the editor importing it. Only iOS and macOS have a table that shows a map without
/// a running game.
public struct MapTablePreviewBuilder {
    /// The 3D view of `map`, seen the way `displayMode` previews it. The map is a snapshot the
    /// view only reads.
    public let makeView: @MainActor (_ map: MapModel, _ displayMode: MapDisplayMode) -> AnyView

    public init(makeView: @escaping @MainActor (_ map: MapModel, _ displayMode: MapDisplayMode) -> AnyView) {
        self.makeView = makeView
    }
}

#if os(visionOS)
/// What the map editor's 3D preview window shows on visionOS: a snapshot of the map the editor
/// took when the window was asked for, and the display mode it is seen in. The window is a scene
/// of its own, so the editor hands the snapshot over through the map root.
@MainActor @Observable
public final class MapTablePreviewModel {
    /// The map as of the moment the window was opened; the window only reads it.
    public private(set) var map: MapModel?
    public private(set) var displayMode: MapDisplayMode = .master
    /// Changes with every snapshot, so a window that is already open builds a new table for it.
    public private(set) var revision = UUID()

    public init() {}

    func show(map: MapModel, displayMode: MapDisplayMode) {
        self.map = map
        self.displayMode = displayMode
        revision = UUID()
    }

    func update(displayMode: MapDisplayMode) {
        guard map != nil, self.displayMode != displayMode else { return }
        self.displayMode = displayMode
    }

    func clear() {
        map = nil
    }
}
#endif

extension MapEditController {
    /// Switches the editor between the 2D canvas and the 3D preview. Entering takes a snapshot of
    /// the working copy, so the 3D view shows the edits so far; editing happens in 2D.
    @MainActor
    func toggleTablePreview(editorModel: MapEditorSession) {
        if editorModel.tablePreviewMap != nil {
            editorModel.tablePreviewMap = nil
            return
        }
        guard editorModel.workingCopy != nil else { return }
        // The pencil toggle must not stay armed under the 3D view.
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        editorModel.isSceneShown = false
        editorModel.tablePreviewMap = makeTablePreviewSnapshot(editorModel: editorModel)
    }

    /// A copy of the working copy with the edits so far, which the 3D view only reads.
    @MainActor
    private func makeTablePreviewSnapshot(editorModel: MapEditorSession) -> MapModel? {
        guard editorModel.workingCopy != nil else { return nil }
        synchronizeWorkingCopy(editorModel: editorModel)
        return editorModel.workingCopy?.copy()
    }

#if os(visionOS)
    /// Opens the 3D preview window with a snapshot of the working copy, or closes it when it is
    /// open. The 2D editor stays where it is and keeps working next to the window; the window
    /// shows the edits as of the moment it was opened.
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
        guard let snapshot = makeTablePreviewSnapshot(editorModel: editorModel) else { return }
        preview.show(map: snapshot, displayMode: editorModel.displayMode)
        scenesManager.openWindow(.mapTablePreview)
    }
#endif
}
