// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@MainActor
@Suite("Code audit 32: small map findings")
struct CodeAudit32MapSmallTests {
    @Test("A wall with coordinates no pixel index holds is filled as far as the picture reaches")
    func hugeCoordinates() {
        let mask = MapWallRaster.fill(
            [CGPoint(x: -1e300, y: -1e300), CGPoint(x: 1e300, y: -1e300), CGPoint(x: 1e300, y: 1e300), CGPoint(x: -1e300, y: 1e300)],
            width: 4,
            height: 3
        )

        #expect(mask.count == 12)
    }

    @Test("An older structural update keeps the light and sight picked in the game")
    func snapshotKeepsPinLight() throws {
        let pinId = UUID()
        func map(light: Double?, vision: CharacterVision?, at time: TimeInterval) -> MapModel {
            MapModel(
                id: MapModel.previewId, name: "Map",
                mapPins: [MapPinModel(id: pinId, name: "Elf", timeInterval: time, lightRadius: light, vision: vision)]
            )
        }
        let incoming = MapSnapshot(map(light: nil, vision: nil, at: 1))
        let local = map(light: 12, vision: .dark, at: 2)

        incoming.apply(to: local)

        #expect(local.mapPins.first?.lightRadius == 12)
        #expect(local.mapPins.first?.vision == .dark)
    }

    @Test("A copy of a map keeps that its rotation was not recorded")
    func duplicateKeepsUnrecordedDegrees() {
        let map = MapModel(id: UUID(), name: "Old", hasRecordedDegrees: false)

        #expect(!map.duplicate().hasRecordedDegrees)
    }

    @Test("A hex radius near zero gives a cell that can be counted with")
    func tinyHexRadius() {
        let cell = MapHexCell(of: [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 200)], radius: 1e-300)

        #expect(abs(cell.column) <= 1_000_000)
        #expect(abs(cell.row) <= 1_000_000)
    }

    @Test("A texture Photo and a 3D Object are links of the map that wears them")
    func textureAndSceneLinks() {
        let textureId = UUID()
        let objectId = UUID()
        let wall = MapEntryModel(id: UUID(), name: "Wall", content: "", coordinates: [], roomType: .wall, textureId: textureId)
        let bare = MapModel(id: MapModel.previewId, name: "Map")
        let dressed = MapModel(id: MapModel.previewId, name: "Map", entries: [wall], sceneObjectId: objectId)

        let added = dressed.changedLinkRegisterModels(oldValue: bare).added.map(\.destination)
        let removed = bare.changedLinkRegisterModels(oldValue: dressed).removed.map(\.destination)

        #expect(added.contains(ItemRowModel(itemId: textureId, typeId: .photo)))
        #expect(added.contains(ItemRowModel(itemId: objectId, typeId: .space)))
        #expect(removed.count == 2)
    }

    @Test("Settlement settings saved before a setting was added are still read")
    func olderSettlementSettings() throws {
        let settings = try JSONDecoder().decode(MapSettlementSettings.self, from: Data(#"{"hasWall":true,"name":"Ford"}"#.utf8))

        #expect(settings.hasWall)
        #expect(settings.name == "Ford")
        #expect(settings.hasMarket)
    }

    @Test("The hex size moved in the editor without a grid draws none")
    func hexScaleWithoutGrid() throws {
        let map = MapModel(id: MapModel.previewId, name: "Map", entries: [], width: 600, height: 400)
        let root = MapRootModel.previewFixture(models: [map])
        let stored = root.editController.itemController.itemSync(for: map.id) ?? map
        let session = MapEditorSession(
            map: stored,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master),
            actions: MapEditorActions()
        )
        let controller = MapEditController(editController: root.editController)
        controller.prepareWorkingCopy(from: stored, editorModel: session)
        let scale = (try #require(session.workingCopy)).hexMapScale

        controller.updateHexScale(scale + 20, editorModel: session)

        let working = try #require(session.workingCopy)
        #expect(working.hexMapScale != scale)
        #expect(working.entries.isEmpty)
    }
}
