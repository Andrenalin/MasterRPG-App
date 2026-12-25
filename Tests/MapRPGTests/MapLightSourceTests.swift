// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

@Suite("Lights of a map")
struct MapLightSourceTests {
    /// 10 units to the meter: a candle reaches 20, a fireplace 60.
    private let canvas = CGSize(width: 300, height: 100)

    private func box(
        _ type: MapRoomType, _ x: Double, _ y: Double, _ width: Double, _ height: Double, kind: MapFurnitureKind? = nil,
        isShown: Bool = false
    ) -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)],
            roomType: type, furnitureKind: kind, isShown: isShown
        )
    }

    /// A fireplace with its middle at (x, 50).
    private func fire(at x: Double, isBurning: Bool = true) -> MapEntryModel {
        box(.furniture, x - 5, 45, 10, 10, kind: .fireplace, isShown: isBurning)
    }

    /// A wall from top to bottom between x 98 and 102.
    private var wall: MapEntryModel { box(.wall, 98, 0, 4, 100) }

    private func pin(_ x: Double, light: Double = 0, isPlayer: Bool = true) -> MapPinModel {
        MapPinModel(id: UUID(), name: "", location: CGPoint(x: x, y: 50), isPlayer: isPlayer, lightRadius: light)
    }

    private func lighting(_ entries: [MapEntryModel], _ pins: [MapPinModel]) -> MapLighting {
        MapLighting(entries: entries, walls: [], pins: pins, canvas: canvas, pixelsPerMeter: 10)
    }

    @Test("Candles, torches, lanterns, fires and lamps give light, other furniture none")
    func kinds() {
        #expect(MapFurnitureKind.candle.lightMeters == 2)
        #expect(MapFurnitureKind.wallTorch.lightMeters == 5)
        #expect(MapFurnitureKind.lantern.lightMeters == 10)
        for kind: MapFurnitureKind in [.fireplace, .candelabrum, .brazier, .forge, .floorLamp, .deskLamp, .lightPanel] {
            #expect(kind.lightMeters != nil, "\(kind)")
        }
        #expect(MapFurnitureKind.table.lightMeters == nil)
        #expect(!box(.furniture, 0, 0, 10, 10, kind: .table, isShown: true).isBurning)
        #expect(!fire(at: 50, isBurning: false).isBurning)
        #expect(fire(at: 50).isBurning)
    }

    @Test("A burning fire lights its surroundings for a player who can see them, even from far off")
    func seenFromAfar() {
        let lit = lighting([fire(at: 250)], [pin(10)])
        #expect(lit.isLit(CGPoint(x: 240, y: 50)))
        #expect(lit.isLit(CGPoint(x: 200, y: 50)))
        #expect(!lit.isLit(CGPoint(x: 150, y: 50)), "out of the reach of the fire, and the player has no light")
        #expect(!lighting([fire(at: 250, isBurning: false)], [pin(10)]).isLit(CGPoint(x: 240, y: 50)))
    }

    @Test("Behind a wall or a closed door a fire shows nothing; the door opened, it does")
    func hidden() {
        let target = CGPoint(x: 150, y: 50)
        #expect(!lighting([wall, fire(at: 150)], [pin(50)]).isLit(target))
        #expect(!lighting([wall, box(.door, 98, 40, 4, 20), fire(at: 150)], [pin(50)]).isLit(target))
        #expect(lighting([wall, box(.door, 98, 40, 4, 20, isShown: true), fire(at: 150)], [pin(50)]).isLit(target))
    }

    @Test("Without a player's pin nobody sees a fire, and on a hex map it opens no cell")
    func nobody() {
        #expect(!lighting([fire(at: 150)], []).isLit(CGPoint(x: 150, y: 50)))
        #expect(!lighting([fire(at: 150)], [pin(150, isPlayer: false)]).isLit(CGPoint(x: 150, y: 50)))
        let cell = box(.hexGrid, 130, 30, 40, 40)
        #expect(!lighting([cell, fire(at: 150)], []).isLit(CGPoint(x: 150, y: 50)))
    }

    @Test("What a player sees of a fire stays in the memory, what a wall hides from them does not")
    @MainActor
    func memory() {
        let map = MapModel(id: UUID(), name: "M", entries: [box(.wall, 98, 0, 4, 60), fire(at: 150)], mapPins: [pin(10)])
        map.width = canvas.width
        map.height = canvas.height
        map.pixelsPerMeter = 10
        map.setFlashlight(true)
        map.exploreByLight()

        // Below the end of the wall the player at (10, 50) looks past it.
        #expect(map.flashlight?.isExplored(CGPoint(x: 150, y: 80), canvas: canvas) == true)
        #expect(map.flashlight?.isExplored(CGPoint(x: 120, y: 30), canvas: canvas) == false)
    }

    @Test("A pin reaches the lights next to it, not those further off or behind a wall")
    @MainActor
    func reach() {
        let near = fire(at: 40), far = fire(at: 70), behind = fire(at: 110)
        let map = MapModel(id: UUID(), name: "M", entries: [wall, near, far, behind], mapPins: [])
        map.width = canvas.width
        map.height = canvas.height
        map.pixelsPerMeter = 10

        #expect(map.lightsInReach(of: [pin(25)]) == [near.id])
        #expect(map.lightsInReach(of: [pin(95)]).isEmpty, "the fire behind the wall is near, but not to be reached")
        #expect(map.lightsInReach(of: []).isEmpty)
    }

    @Test("A game starts with the lights as the map has them: rooms hidden, burning lights burning")
    @MainActor
    func gameStart() {
        let room = box(.room, 0, 0, 90, 100, isShown: true)
        let burning = fire(at: 40)
        let map = MapModel(id: UUID(), name: "M", entries: [room, burning], mapPins: [])
        map.displayState = DisplayStateMask.totalHidden.rawValue
        let shown = map.entries.filter(\.isShown).map(\.id)
        #expect(shown == [burning.id])
    }

    @Test("A generated house has lights, lit where people live; a ruined one is dark", arguments: [1, 2, 3, 4, 5] as [UInt64])
    func generated(seed: UInt64) {
        var settings = MapGeneratorSettings()
        settings.seed = seed
        settings.purpose = .tavern
        let lights = MapGeneratorBuilder.generate(settings).plan.furniture.filter { $0.kind.lightMeters != nil }
        #expect(!lights.isEmpty)
        let burning = lights.filter(\.isLit)
        #expect(!burning.isEmpty)
        settings.condition = .ruined
        let dark = MapGeneratorBuilder.generate(settings).plan.furniture.filter(\.isLit)
        #expect(dark.isEmpty)
    }

    @Test("Only rooms people live in are mostly lit")
    func shares() {
        #expect(MapGeneratorFurnisher.litShare(of: .commonRoom, condition: .intact) > 0.5)
        #expect(MapGeneratorFurnisher.litShare(of: .burialChamber, condition: .intact) < 0.5)
        #expect(MapGeneratorFurnisher.litShare(of: .commonRoom, condition: .abandoned) == 0)
        for period in MapPeriod.allCases {
            let lights = MapGeneratorFurnisher.lights(for: .commonRoom, period: period)
            #expect(!lights.isEmpty)
            #expect(lights.allSatisfy { $0.kind.periods.contains(period) && $0.kind.lightMeters != nil }, "\(period)")
        }
    }
}
#endif
