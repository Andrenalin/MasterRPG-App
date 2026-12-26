// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import SwiftUI

@testable import MapRPG

/// A map open in the editor the way the editor view sets it up: the working copy, the session and
/// the action router. Shared by the map editor suites.
@MainActor
struct MapEditorTestContext {
    let root: MapRootModel
    let map: MapModel
    let controller: MapEditController
    let session: MapEditorSession
    let router: MapEditorActionRouter

    init(
        map: MapModel,
        image: AKImage = AKImage(),
        containerSize: CGSize = CGSize(width: 400, height: 400),
        mode: MapMode = .edit,
        isTileEditor: Bool = false,
        activeEntryId: UUID? = nil
    ) {
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        root.editController.editorModel.sheetEditorModel.entryId = activeEntryId
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map,
            image: image,
            photoDegrees: 0,
            containerSize: containerSize,
            configuration: MapEditorConfiguration(mode: mode, displayMode: .master, isTileEditor: isTileEditor)
        )
        if isTileEditor {
            controller.prepareTileWorkingCopy(from: map, editorModel: session)
        } else {
            controller.prepareWorkingCopy(from: map, editorModel: session)
            session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
            controller.changeMap(map: map, currentEntryId: activeEntryId, editorModel: session)
        }
        let router = MapEditorActionRouter(
            session: session,
            editController: root.editController,
            mapEditController: controller,
            map: map,
            root: root
        )
        session.installActionRouter(router)

        self.root = root
        self.map = map
        self.controller = controller
        self.session = session
        self.router = router
    }

    /// An empty map of the given size, with `tileCoordinates` as its tile.
    static func map(
        name: String,
        entries: [MapEntryModel] = [],
        width: Double = 400,
        height: Double = 400,
        pixelsPerMeter: Double = 0,
        tileCoordinates: [CGPoint] = []
    ) -> MapModel {
        MapModel(
            id: UUID(),
            name: name,
            entries: entries,
            displayConfig: DisplayConfigModel(
                id: UUID(),
                tileCoordinates: tileCoordinates,
                border: DisplayBorderViewModel(id: UUID())
            ),
            width: width,
            height: height,
            mapPins: [],
            pixelsPerMeter: pixelsPerMeter
        )
    }
}
#endif
