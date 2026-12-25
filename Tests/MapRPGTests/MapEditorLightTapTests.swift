// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

/// What a tap on a light does, depending on who taps.
@MainActor
@Suite("Map editor light taps")
struct MapEditorLightTapTests {
    private final class Spy {
        var mapUpdates = 0
        var asked: [UUID] = []
        var coMaster: [UUID] = []
    }

    private struct Fixture {
        var session: MapEditorSession
        var map: MapModel
        var near: MapEntryModel
        var far: MapEntryModel
        var spy: Spy

        @MainActor
        func isBurning(_ light: MapEntryModel) -> Bool {
            map.entries.first { $0.id == light.id }?.isBurning == true
        }
    }

    private func candle(at x: Double) -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: x, y: 45), CGPoint(x: x + 4, y: 45), CGPoint(x: x + 4, y: 49), CGPoint(x: x, y: 49)],
            roomType: .furniture, furnitureKind: .candle
        )
    }

    private func makeFixture(mode: MapMode, display: MapDisplayMode, isSolo: Bool = false) -> Fixture {
        let playerId = UUID()
        let near = candle(at: 30), far = candle(at: 200)
        let persistent = MapModel(
            id: UUID(), name: "Lights", entries: [near, far],
            mapPins: [MapPinModel(id: playerId, name: "Hero", location: CGPoint(x: 20, y: 47), isPlayer: true, players: [playerId])]
        )
        persistent.width = 300
        persistent.height = 100
        persistent.pixelsPerMeter = 10
        persistent.setFlashlight(true)
        let root = MapRootModel.previewFixture(models: [persistent])
        let map = root.gameController.gameItem(for: persistent.id)
        let spy = Spy()
        let coMaster = isSolo
            ? MapCoMasterActions(door: { _ in }, room: { _ in }, light: { spy.coMaster.append($0) })
            : nil
        let session = MapEditorSession(
            map: map, image: AKImage(), photoDegrees: 0, containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: mode, displayMode: display, playerPinId: mode == .player ? playerId : nil),
            actions: MapEditorActions(
                sendMapUpdates: { spy.mapUpdates += 1 }, coMaster: coMaster, switchLight: { spy.asked.append($0) }
            )
        )
        session.installActionRouter(MapEditorActionRouter(
            session: session, editController: root.editController,
            mapEditController: MapEditController(editController: root.editController), map: map, root: root
        ))
        return Fixture(session: session, map: map, near: near, far: far, spy: spy)
    }

    @Test("The game master switches any light at once, and the players get the map")
    func gameMaster() {
        let fixture = makeFixture(mode: .gameMaster, display: .master)
        #expect(Set(fixture.session.switchableLights(of: fixture.map).map(\.id)) == [fixture.near.id, fixture.far.id])
        #expect(fixture.session.lightHitTargetsAreEnabled)

        fixture.session.route(.toggleLight(fixture.far.id))
        #expect(fixture.isBurning(fixture.far))
        #expect(fixture.spy.mapUpdates == 1)
        fixture.session.route(.toggleLight(fixture.far.id))
        #expect(!fixture.isBurning(fixture.far))
    }

    @Test("A player reaches only the light beside their pin and asks the game master for it")
    func player() {
        let fixture = makeFixture(mode: .player, display: .player)
        #expect(fixture.session.switchableLights(of: fixture.map).map(\.id) == [fixture.near.id])
        #expect(fixture.session.lightHitTargetsAreEnabled)

        fixture.session.route(.toggleLight(fixture.near.id))
        #expect(fixture.spy.asked == [fixture.near.id])
        #expect(!fixture.isBurning(fixture.near), "nothing changes until the game master answers")
    }

    @Test("The host of a Solo Game reaches the light beside the party, and the game decides")
    func soloHost() {
        let fixture = makeFixture(mode: .gameMaster, display: .player, isSolo: true)
        #expect(fixture.session.switchableLights(of: fixture.map).map(\.id) == [fixture.near.id])

        fixture.session.route(.toggleLight(fixture.near.id))
        #expect(fixture.spy.coMaster == [fixture.near.id])
    }

    @Test("Outside the flashlight mode there is nothing to switch on the map")
    func flashlightOff() {
        let fixture = makeFixture(mode: .gameMaster, display: .master)
        fixture.map.setFlashlight(false)
        #expect(fixture.session.switchableLights(of: fixture.map).isEmpty)
    }
}
#endif
