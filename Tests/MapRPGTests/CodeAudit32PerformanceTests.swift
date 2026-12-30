// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// CODE_AUDIT_32 §7: the lighting is shared by everything that asks after one change, and pins that move no light are
/// cheap to write.
@MainActor
@Suite("Code audit 32 performance: maps")
struct CodeAudit32MapPerformanceTests {
    private func map() -> MapModel {
        let map = MapModel(id: UUID(), name: "Cellar")
        map.setFlashlight(true)
        map.mapPins = [
            MapPinModel(id: UUID(), name: "Elf", location: CGPoint(x: 100, y: 100), isShown: true, isPlayer: true),
            MapPinModel(id: UUID(), name: "Rat", location: CGPoint(x: 900, y: 700), isShown: true),
        ]
        return map
    }

    @Test("The visible pins asked at once are those each pin's own answer gives")
    func visiblePins() {
        let map = map()
        #expect(map.pinsVisibleToPlayers.map(\.id) == map.mapPins.filter { map.isPinVisibleToPlayers($0) }.map(\.id))
    }

    @Test("A moved light is seen by the next question")
    func cacheFollowsChanges() {
        let map = map()
        let monster = map.mapPins[1]
        #expect(!map.isPinVisibleToPlayers(monster))

        var pins = map.mapPins
        pins[0].location = monster.location
        pins[0].lightRadius = MapPinLight.torch.meters
        map.mapPins = pins

        #expect(map.isPinVisibleToPlayers(monster))
    }

    @Test("Only what a player's pin lights counts for exploring")
    func explorers() {
        var pins = map().mapPins
        let before = MapModel.explorers(among: pins)
        pins[1].location = .zero
        pins[0].isDead = true
        #expect(MapModel.explorers(among: pins) == before)

        pins[0].location.x += 1
        #expect(MapModel.explorers(among: pins) != before)
    }

    @Test("A canvas of the pass that draws nothing is not mounted")
    func canvasPhases() {
        #expect(MapRoomCanvasPhase.base.draws(in: .master))
        #expect(MapRoomCanvasPhase.base.draws(in: .reader))
        #expect(MapRoomCanvasPhase.fog.draws(in: .player))
        #expect(!MapRoomCanvasPhase.base.draws(in: .player))
        #expect(!MapRoomCanvasPhase.fog.draws(in: .master))
        #expect(!MapRoomCanvasPhase.fog.draws(in: .reader))
    }
}
#endif
