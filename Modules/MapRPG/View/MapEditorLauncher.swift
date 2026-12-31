// @copyright André Trettin

import CoreRPG

import SwiftUI

/// The two editors a map offers: the full map editor and the cover-tile editor. One place decides
/// the route and the window of each and what has to be selected before a window opens, so the
/// toolbar buttons and the display configuration cannot drift apart again.
/// See CODE_AUDIT_26 §5.23.
enum MapEditorKind: Equatable {
    case map
    case tile

    /// The destination of the navigation stack (iOS, tvOS).
    func route(for mapId: UUID) -> MapEditorRoute {
        switch self {
        case .map: .mapEditor(mapId)
        case .tile: .mapTileEditor(mapId)
        }
    }

    /// The window (macOS, visionOS).
    var sceneId: SceneId {
        switch self {
        case .map: .mapEditor
        case .tile: .mapTileEditor
        }
    }

    /// Whether the editor can be opened for `model`. The iOS editor is a full-screen cover that draws nothing, not even the
    /// button to close it, without a photo; a window can always be closed. Every button that opens an editor asks here.
    @MainActor
    func isAvailable(for model: MapModel) -> Bool {
#if os(iOS)
        model.photoId != nil
#else
        true
#endif
    }

    /// Opens this editor for `model`. A window shows the item selected in the editor model, which
    /// is set to `model` before it opens; the navigation stack carries the id in its route.
    /// With `showsTablePreview`, the map editor goes on to its 3D preview once the map is there.
    @MainActor
    func open(
        model: MapModel, root: MapRootModel, navigator: Navigator, scenesManager: ScenesManager, showsTablePreview: Bool = false
    ) {
        // Set by every open, so a request that was never taken up does not turn a later one into 3D.
        root.tablePreviewRequest = showsTablePreview ? model.id : nil
#if os(visionOS) || os(macOS)
        root.editController.editorModel.sheetEditorModel.itemId = model.id
        scenesManager.openWindow(sceneId)
#else
        navigator.navigate(to: route(for: model.id))
#endif
    }
}
