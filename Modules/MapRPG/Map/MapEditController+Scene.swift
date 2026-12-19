// @copyright André Trettin

import CoreRPG
import SwiftUI

extension MapEditController {
    /// Switches the editor between the 2D canvas and the 3D scene of the scanned building. The scene is read-only:
    /// editing happens in 2D, which keeps its state while the scene covers it.
    @MainActor
    func toggleScene(editorModel: MapEditorSession) {
        if editorModel.isSceneShown {
            editorModel.isSceneShown = false
            return
        }
        // The pencil toggle must not stay armed under the 3D view, and the 3D table preview gives way.
        editorModel.setPencilDrawing(false)
        editorModel.clearSelections()
        editorModel.isTablePreview = false
        editorModel.isSceneShown = true
    }
}
