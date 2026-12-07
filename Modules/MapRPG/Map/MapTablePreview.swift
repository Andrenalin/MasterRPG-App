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
        synchronizeWorkingCopy(editorModel: editorModel)
        editorModel.tablePreviewMap = editorModel.workingCopy?.copy()
    }
}
