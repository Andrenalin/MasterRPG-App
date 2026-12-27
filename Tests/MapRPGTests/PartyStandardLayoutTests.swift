// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation
import Testing

@testable import MapRPG

@Suite("Party standard layout")
struct PartyStandardLayoutTests {
    private static func heroIndices(_ figures: [PartyStandardLayout.Figure]) -> [Int] {
        figures.compactMap { figure in
            if case .hero(let index) = figure.content { index } else { nil }
        }
    }

    @Test("Every hero up to the limit has a figure of its own", arguments: 1 ... PartyStandardLayout.maximumFigures)
    func everyHeroStands(count: Int) {
        let figures = PartyStandardLayout.figures(count: count)

        #expect(figures.count == count)
        #expect(Self.heroIndices(figures).sorted() == Array(0 ..< count))
    }

    @Test("A larger party gets a count in place of those who do not fit")
    func largePartyIsCounted() {
        let figures = PartyStandardLayout.figures(count: 9)

        #expect(figures.count == PartyStandardLayout.maximumFigures)
        #expect(Self.heroIndices(figures).count == PartyStandardLayout.maximumFigures - 1)
        #expect(figures.contains { $0.content == .more(4) })
    }

    @Test("The figures stay inside the canvas, the ones behind are drawn first", arguments: [1, 2, 3, 4, 5, 6, 12])
    func figuresFitTheCanvas(count: Int) {
        let figures = PartyStandardLayout.figures(count: count)

        for figure in figures {
            #expect(abs(figure.feet.x) + figure.size.width / 2 <= PartyStandardLayout.canvas.width / 2)
            #expect(figure.feet.y >= -PartyStandardLayout.canvasDepth)
        }
        #expect(figures.map(\.feet.y) == figures.map(\.feet.y).sorted(by: >))
    }

    @Test("A party without heroes has no figures")
    func emptyParty() {
        #expect(PartyStandardLayout.figures(count: 0).isEmpty)
    }

    @Test("Only player pins are heroes, hidden ones for the game master only, in the same order everywhere")
    func heroesOfPins() {
        let shown = MapPinModel(id: UUID(), name: "Shown", isPlayer: true)
        var hidden = MapPinModel(id: UUID(), name: "Hidden", isPlayer: true)
        hidden.isShown = false
        let monster = MapPinModel(id: UUID(), name: "Goblin")

        let forMaster = PartyHero.party(of: [monster, hidden, shown], includesHidden: true)
        let forPlayer = PartyHero.party(of: [monster, hidden, shown], includesHidden: false)

        #expect(Set(forMaster.map(\.id)) == [shown.id, hidden.id])
        #expect(forMaster == PartyHero.party(of: [shown, hidden, monster], includesHidden: true))
        #expect(forMaster.first { $0.id == hidden.id }?.isHidden == true)
        #expect(forPlayer.map(\.id) == [shown.id])
    }
}
#endif
