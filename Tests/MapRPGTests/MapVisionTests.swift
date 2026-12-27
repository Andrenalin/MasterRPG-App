// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

@Suite("Night vision and darkvision")
struct MapVisionTests {
    /// 10 units to the meter: dark sight reaches 500, a torch 50.
    private let canvas = CGSize(width: 800, height: 100)

    private func box(_ type: MapRoomType, _ x: Double, _ width: Double, height: Double = 100) -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: x, y: 0), CGPoint(x: x + width, y: 0), CGPoint(x: x + width, y: height), CGPoint(x: x, y: height)],
            roomType: type
        )
    }

    private func pin(_ x: Double, sight: CharacterVision = .normal, light: Double = 0, isPlayer: Bool = true) -> MapPinModel {
        let id = UUID()
        return MapPinModel(
            id: id, name: "", location: CGPoint(x: x, y: 50), isPlayer: isPlayer, players: [id], lightRadius: light,
            characterVision: sight
        )
    }

    private func lighting(_ entries: [MapEntryModel], _ pins: [MapPinModel]) -> MapLighting {
        MapLighting(entries: entries, walls: [], pins: pins, canvas: canvas, pixelsPerMeter: 10)
    }

    @Test("Darkvision sees 50 meters without any light, not further and not through a wall")
    func darkvision() {
        let open = lighting([], [pin(10, sight: .dark)])
        #expect(open.isVisible(CGPoint(x: 400, y: 50)))
        #expect(!open.isLit(CGPoint(x: 400, y: 50)), "seen, not lit")
        #expect(!open.isVisible(CGPoint(x: 600, y: 50)), "further than 50 m")

        let walled = lighting([box(.wall, 198, 4)], [pin(10, sight: .dark)])
        #expect(walled.isVisible(CGPoint(x: 150, y: 50)))
        #expect(!walled.isVisible(CGPoint(x: 300, y: 50)))
        #expect(!lighting([], [pin(10)]).isVisible(CGPoint(x: 400, y: 50)), "normal sight")
    }

    @Test("Night vision needs a light in sight within 50 meters")
    func nightVision() {
        let elf = pin(10, sight: .night)
        let far = CGPoint(x: 300, y: 50)
        #expect(!lighting([], [elf]).isVisible(far), "no light at all")
        #expect(lighting([], [elf, pin(200, light: 2)]).isVisible(far), "another's candle is in sight")
        #expect(lighting([], [pin(10, sight: .night, light: 2)]).isVisible(far), "the own candle counts")
        #expect(!lighting([box(.wall, 100, 4)], [elf, pin(200, light: 2)]).isVisible(far), "the light is behind a wall")
        #expect(!lighting([], [elf, pin(600, light: 2)]).isVisible(far), "the light is further than 50 m")
    }

    @Test("Each viewer sees with their own pin; a monster shows to whoever sees it")
    func viewers() {
        let elf = pin(10, sight: .dark), human = pin(20)
        let monster = pin(300, isPlayer: false)
        let lights = lighting([], [elf, human, monster])

        #expect(monster.isVisibleToPlayers(hiddenBy: [], lighting: lights), "one of the party sees it")
        #expect(monster.isVisibleToPlayers(hiddenBy: [], lighting: lights, viewers: [elf.id]))
        #expect(!monster.isVisibleToPlayers(hiddenBy: [], lighting: lights, viewers: [human.id]))
        #expect(lights.sightInDark(of: [human.id]).isEmpty)
        #expect(lights.sightInDark(of: [elf.id]).count == 1)
        #expect(lights.sightInDark().count == 1)
    }

    @Test("A monster's sight and a hidden pin's show the party nothing")
    func onlyTheShownParty() {
        let monster = pin(10, sight: .dark, isPlayer: false)
        #expect(!lighting([], [monster]).isVisible(CGPoint(x: 300, y: 50)))
        var hidden = pin(10, sight: .dark)
        hidden.isShown = false
        #expect(!lighting([], [hidden]).isVisible(CGPoint(x: 300, y: 50)))
    }

    @Test("A device sees with the pins it controls, and with the whole party's where it controls none")
    @MainActor
    func devices() {
        let elf = pin(10, sight: .dark), human = pin(20)
        let map = MapModel(id: UUID(), name: "M", mapPins: [elf, human])
        #expect(map.viewersInDark(controlledBy: elf.id) == [elf.id])
        #expect(map.viewersInDark(controlledBy: human.id) == [human.id])
        #expect(map.viewersInDark(controlledBy: UUID()) == nil)
        #expect(map.viewersInDark(controlledBy: nil) == nil)
    }

    @Test("The grey lies where the dark is seen into, and not where light falls")
    @MainActor
    func grey() throws {
        let map = MapModel(id: UUID(), name: "M", mapPins: [pin(100, sight: .dark, light: 5)])
        map.width = canvas.width
        map.height = canvas.height
        map.pixelsPerMeter = 10
        map.setFlashlight(true)

        let image = try #require(MapDarkness(map: map)?.greyImage())
        func alpha(at x: Double) throws -> Int {
            let data = try #require(image.dataProvider?.data) as Data
            let column = Int(x / canvas.width * Double(image.width))
            return Int(data[(image.height / 2) * image.bytesPerRow + column * 4 + 3])
        }
        #expect(try alpha(at: 105) < 20, "in the torch light, in color")
        #expect(try alpha(at: 400) > 240, "seen in the dark, grey")
        #expect(try alpha(at: 700) == 0, "not seen")
        #expect(MapDarkness(map: map, viewers: [])?.greyImage() == nil)
    }

    @Test("The pin's menu sets a sight, and picking the Character's own follows the Character again")
    func menu() {
        var elf = pin(0, sight: .night)
        #expect(elf.sight == .night)
        #expect(!elf.canApply(.sight(.night)))
        elf.apply(.sight(.dark))
        #expect(elf.sight == .dark)
        elf.apply(.sight(.normal))
        #expect(elf.sight == .normal)
        elf.apply(.sight(.night))
        #expect(elf.vision == nil, "the Character's own again")
        #expect(elf.sight == .night)
    }

    @Test("The sight travels with the pin")
    func codable() throws {
        var elf = pin(0, sight: .night)
        elf.vision = .dark
        let decoded = try JSONDecoder().decode(MapPinModel.self, from: JSONEncoder().encode(elf))
        #expect(decoded.vision == .dark)
        #expect(decoded.characterVision == .night)
    }
}
#endif
