// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import AdventureRPG

/// Co-Master game: hours to places, the party's limit on creatures, and the party.
@Suite("Co-Master plan")
struct CoMasterPlanTests {
    @Test("Hours become places and size", arguments: [
        (1, 1, AdventureGeneratorSize.small), (2, 2, .medium), (3, 3, .medium),
        (4, 3, .large), (5, 4, .large), (6, 5, .large)
    ])
    func shape(hours: Int, places: Int, size: AdventureGeneratorSize) {
        #expect(CoMasterPlan.shape(forHours: hours) == CoMasterPlan.Shape(places: places, size: size))
    }

    @Test("Hours outside the range are held to it")
    func hoursClamped() {
        #expect(CoMasterPlan.shape(forHours: 0) == CoMasterPlan.shape(forHours: 1))
        #expect(CoMasterPlan.shape(forHours: 40) == CoMasterPlan.shape(forHours: 6))
    }

    @Test("The places fit the generator's own limit")
    func placesFitGenerator() {
        for hours in CoMasterPlan.hoursRange {
            #expect(AdventureGeneratorSettings.locationCountRange.contains(CoMasterPlan.shape(forHours: hours).places))
        }
    }

    @Test("The creature limit grows with the party and the danger and is never zero")
    func creatureLimit() {
        let four = CoMasterParty(players: 4, level: 3)
        #expect(CoMasterPlan.creatureLimit(party: four, danger: .easy) == 2)
        #expect(CoMasterPlan.creatureLimit(party: four, danger: .moderate) == 3)
        #expect(CoMasterPlan.creatureLimit(party: four, danger: .dangerous) == 4)
        #expect(CoMasterPlan.creatureLimit(party: four, danger: .deadly) == 6)
        #expect(CoMasterPlan.creatureLimit(party: CoMasterParty(players: 1, level: 1), danger: .easy) == 1)
        #expect(CoMasterPlan.creatureLimit(party: CoMasterParty(players: 0, level: 1), danger: .easy) == 1)
    }

    @Test("A party is held to its ranges")
    func partyClamped() {
        #expect(CoMasterParty(players: 99, level: 0).clamped == CoMasterParty(players: 8, level: 1))
    }
}
#endif
