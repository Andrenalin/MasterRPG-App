// @copyright André Trettin

import Foundation
import Testing

@testable import GameRPG

/// Co-Master game: the story from the intro to the ending, the order the co-master is given and where the party may pass.
@Suite("Co-Master director")
struct CoMasterDirectorTests {
    private func order(_ situation: CoMasterSituation, places: Int = 2) -> CoMasterOrder {
        CoMasterDirector.order(for: situation, placeCount: places)
    }

    @Test("The story starts with the intro, which the co-master reads")
    func intro() {
        let start = CoMasterSituation()
        #expect(order(start) == .readIntro)
        #expect(CoMasterDirector.actions(for: .readIntro) == [.beginAdventure])
        let next = CoMasterDirector.apply(.beginAdventure, to: start, placeCount: 2)
        #expect(next.stage == .place(0))
        #expect(order(next) == .enterPlace(0))
    }

    @Test("Entering the place leads to exploring")
    func enter() {
        var situation = CoMasterSituation(stage: .place(0))
        situation = CoMasterDirector.apply(.enterPlace, to: situation, placeCount: 2)
        situation.livingFoesInPlace = 3
        #expect(order(situation) == .explore)
    }

    @Test("Creatures in the party's room start a battle; a battle ends when all are down")
    func battle() {
        var situation = CoMasterSituation(stage: .place(0), placeEntered: true, livingFoesInPlace: 3)
        situation.foesInPartyRoom = ["Goblin", "Goblin"]
        #expect(order(situation) == .startBattle(foes: ["Goblin", "Goblin"]))
        situation = CoMasterDirector.apply(.startBattle, to: situation, placeCount: 2)
        #expect(order(situation) == .fight(allDown: false))
        #expect(CoMasterDirector.actions(for: .fight(allDown: false)).isEmpty, "nobody leaves a battle")
        situation.foesInPartyRoom = []
        situation.livingFoesInPlace = 1
        #expect(order(situation) == .fight(allDown: true))
        #expect(CoMasterDirector.actions(for: .fight(allDown: true)) == [.endBattle])
        situation = CoMasterDirector.apply(.endBattle, to: situation, placeCount: 2)
        #expect(order(situation) == .explore)
    }

    @Test("A place without a living creature is cleared; the last place leads to the ending")
    func cleared() {
        let first = CoMasterSituation(stage: .place(0), placeEntered: true)
        #expect(order(first) == .placeCleared(isLast: false))
        let last = CoMasterSituation(stage: .place(1), placeEntered: true)
        #expect(order(last) == .placeCleared(isLast: true))
        #expect(CoMasterDirector.actions(for: .placeCleared(isLast: false)) == [.leavePlace])
    }

    @Test("Leaving a place goes to the next place with the map not yet entered, then to the ending, then the end")
    func leaving() {
        var situation = CoMasterSituation(stage: .place(0), placeEntered: true, battleIsRunning: true)
        situation = CoMasterDirector.apply(.leavePlace, to: situation, placeCount: 2)
        #expect(situation.stage == .place(1))
        #expect(!situation.placeEntered)
        #expect(!situation.battleIsRunning)
        situation = CoMasterDirector.apply(.leavePlace, to: situation, placeCount: 2)
        #expect(situation.stage == .ending)
        #expect(order(situation) == .readEnding)
        situation = CoMasterDirector.apply(.finish, to: situation, placeCount: 2)
        #expect(order(situation) == .finished)
        #expect(CoMasterDirector.actions(for: .finished).isEmpty)
    }

    @Test("Leaving is offered while exploring, not in a battle")
    func leavingWhileExploring() {
        #expect(CoMasterDirector.actions(for: .explore) == [.leavePlace])
    }

    @Test("An action that does not fit the stage changes nothing")
    func misfit() {
        let intro = CoMasterSituation()
        for action in [CoMasterAction.enterPlace, .startBattle, .endBattle, .leavePlace, .finish] {
            let result = CoMasterDirector.apply(action, to: intro, placeCount: 2)
            // The battle flags only change inside a place; a misfit at the intro leaves the intro.
            #expect(result.stage == .intro, "\(action)")
        }
        let ending = CoMasterSituation(stage: .ending)
        #expect(CoMasterDirector.apply(.beginAdventure, to: ending, placeCount: 2).stage == .ending)
    }

    @Test("An adventure without places goes from the intro to the ending")
    func noPlaces() {
        let result = CoMasterDirector.apply(.beginAdventure, to: CoMasterSituation(), placeCount: 0)
        #expect(result.stage == .ending)
    }

    @Test("Doors and stairs: a battle and living creatures hold the party back")
    func passage() {
        #expect(CoMasterDirector.passage(battleIsRunning: false, lockedByFoes: false) == .allowed)
        #expect(CoMasterDirector.passage(battleIsRunning: false, lockedByFoes: true) == .blockedByFoes)
        #expect(CoMasterDirector.passage(battleIsRunning: true, lockedByFoes: false) == .battleRunning)
        #expect(CoMasterDirector.passage(battleIsRunning: true, lockedByFoes: true) == .battleRunning)
    }
}
