// @copyright André Trettin

#if canImport(Testing) && (os(iOS) || os(visionOS))
import CoreRPG
import Foundation
import simd
import SwiftUI
import Testing

@testable import GameRPG
@testable import MapRPG

/// The map editor's 3D table is the game master's table without a game: everything done on it goes into the editor's
/// working copy. A lost early return lets it change a running game, or send the editor's state to the players.
@MainActor
@Suite("3D editor preview", .tags(.table3D))
struct GameTablePreviewTests {
    @Test("Every gesture on the preview changes only the editor's copy and sends nothing")
    func gesturesStayInTheEditor() async throws {
        let pin = MapPinModel(id: UUID(), name: "Ogre", location: CGPoint(x: 100, y: 100))
        let lamp = MapEntryModel(
            id: UUID(), name: "Candle", content: "", coordinates: [CGPoint(x: 300, y: 300), CGPoint(x: 320, y: 300), CGPoint(x: 320, y: 320)],
            roomType: .furniture, furnitureKind: .candle
        )
        let map = MapModel(id: MapModel.previewId, name: "Preview", entries: [lamp], width: 600, height: 400, mapPins: [pin])
        let mapRoot = MapRootModel.previewFixture(models: [map])
        let liveMap = try #require(mapRoot.mapGameControllable.gameModel.itemData[map.id] as? MapModel)
        liveMap.mapPins = [pin]
        liveMap.entries = [lamp]
        let session = MapEditorSession(
            map: liveMap,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master),
            actions: MapEditorActions()
        )
        let controller = MapEditController(editController: mapRoot.editController)
        controller.prepareWorkingCopy(from: liveMap, editorModel: session)
        session.tableLink.attach(session: session, controller: controller)

        let game = GameTableModel(mapRoot: mapRoot, photoRoot: mapRoot.photoRoot)
        var sent = 0
        game.networkActions = NetworkActions(shareId: { _ in sent += 1 }, send: { _ in sent += 1 }, game: { _, _, _ in sent += 1 })
        game.previewLink = session.tableLink
        game.currentMapId = map.id
        game.isGameMaster = true
        game.syncPawnsWithMapPins()
        try #require(game.setup.pinPawns.contains { $0.pinId == pin.id })
        func edited() throws -> MapPinModel {
            try #require(session.workingCopy?.mapPins.first { $0.id == pin.id })
        }

        // The pin menu: a tap opens it, its actions edit the working copy.
        game.pinTapped(pinId: pin.id)
        #expect(game.selectedPinId == pin.id)
        game.performSelectedPinAction(.dead)
        game.performSelectedPinSetting(.size(.large))
        game.performSelectedPinAction(.highlight)
        game.performSelectedPinAction(.battle)
        #expect(try edited().isDead)
        #expect(try edited().size != pin.size)

        let shownBefore = try edited().isShown
        game.pinDoubleTapped(pinId: pin.id)
        #expect(try edited().isShown != shownBefore)

        game.pinDragEnded(pinId: pin.id, position: SIMD3<Float>(0.1, 0, 0.1))
        #expect(try edited().location != pin.location)

        await game.lightTapped(lamp.id)
        #expect(session.workingCopy?.entries.first?.isShown != lamp.isShown)

        #expect(sent == 0)
        let untouched = try #require(liveMap.mapPins.first)
        #expect(untouched.isDead == pin.isDead)
        #expect(untouched.size == pin.size)
        #expect(untouched.isShown == pin.isShown)
        #expect(untouched.location == pin.location)
        #expect(liveMap.entries.first?.isShown == lamp.isShown)
    }
}
#endif
