// @copyright André Trettin

import AdventureRPG
import Foundation
import Testing

@testable import GameRPG

/// Co-Master game: where the party is in a step of the decision tree, what the panel offers and where the party may pass.
@Suite("Co-Master director")
struct CoMasterDirectorTests {
    private let goTarget = UUID()
    private let retreatTarget = UUID()

    private func node(map: Bool, go: Int = 1, retreat: Int = 0) -> CoMasterTree.Node {
        var options = (0..<go).map { CoMasterTree.Option(label: "Go \($0)", targetId: goTarget) }
        options += (0..<retreat).map { CoMasterTree.Option(label: "Run \($0)", targetId: retreatTarget, kind: .retreat) }
        return CoMasterTree.Node(
            id: UUID(), name: "Step", text: "Text", options: options, mapIds: map ? [UUID()] : [], startRoomId: nil
        )
    }

    @Test("A step without a Map shows its choices; without any choice it ends with Finish")
    func reading() {
        let situation = CoMasterSituation()
        #expect(CoMasterDirector.phase(of: node(map: false), in: situation) == .reading)
        let choices = CoMasterDirector.choices(for: node(map: false, go: 3), in: situation)
        #expect(choices.count == 3)
        #expect(choices.first == .option(CoMasterTree.Option(label: "Go 0", targetId: goTarget)))
        #expect(CoMasterDirector.choices(for: node(map: false, go: 0), in: situation) == [.finish])
    }

    @Test("Two choices to one step are two buttons; the same choice written twice is one")
    func twoChoicesToOneStep() {
        let door = CoMasterTree.Option(label: "Open the door", targetId: goTarget)
        let window = CoMasterTree.Option(label: "Climb through the window", targetId: goTarget)
        let step = CoMasterTree.Node(
            id: UUID(), name: "Step", text: "Text", options: [door, window, door], mapIds: [], startRoomId: nil
        )

        let choices = CoMasterDirector.choices(for: step, in: CoMasterSituation())

        #expect(choices == [.option(door), .option(window)])
        #expect(Set(choices.map(\.id)).count == 2)
    }

    @Test("A step whose Map cannot be entered offers its choices and the way out")
    func missingMap() {
        let step = node(map: true, go: 1, retreat: 1)
        let situation = CoMasterSituation(isMapMissing: true)
        #expect(CoMasterDirector.phase(of: step, in: situation) == .reading)
        #expect(CoMasterDirector.choices(for: step, in: situation).count == 2)
    }

    @Test("A step with a Map first has the party enter it")
    func arriving() {
        let step = node(map: true, go: 2, retreat: 1)
        #expect(CoMasterDirector.phase(of: step, in: CoMasterSituation()) == .arriving)
        #expect(CoMasterDirector.choices(for: step, in: CoMasterSituation()) == [.enterMap])
    }

    @Test("Creatures in the room leave the fight and the way out of it; the choices of the story wait")
    func foes() {
        let step = node(map: true, go: 2, retreat: 1)
        let situation = CoMasterSituation(mapIsEntered: true, foesInPartyRoom: ["Goblin"], exits: [CoMasterRoomExit(doorId: UUID(), roomName: "Hall")])
        #expect(CoMasterDirector.phase(of: step, in: situation) == .foes(["Goblin"]))
        let choices = CoMasterDirector.choices(for: step, in: situation)
        #expect(choices == [.startBattle, .option(CoMasterTree.Option(label: "Run 0", targetId: retreatTarget, kind: .retreat))])
        #expect(CoMasterDirector.choices(for: node(map: true, go: 1), in: situation) == [.startBattle], "sometimes fighting is the only way")
    }

    @Test("A battle offers nothing until all foes are down, then its end")
    func fight() {
        let step = node(map: true, go: 1, retreat: 1)
        var situation = CoMasterSituation(mapIsEntered: true, battleIsRunning: true, foesInPartyRoom: ["Goblin"])
        #expect(CoMasterDirector.phase(of: step, in: situation) == .fight(allDown: false))
        #expect(CoMasterDirector.choices(for: step, in: situation).isEmpty)
        situation.foesInPartyRoom = []
        #expect(CoMasterDirector.phase(of: step, in: situation) == .fight(allDown: true))
        #expect(CoMasterDirector.choices(for: step, in: situation) == [.endBattle])
    }

    @Test("A free room offers its doors, the stairs and the choices of the story, never the way out of a fight")
    func exploring() {
        let step = node(map: true, go: 1, retreat: 1)
        let exit = CoMasterRoomExit(doorId: UUID(), roomName: "Hall")
        let situation = CoMasterSituation(mapIsEntered: true, exits: [exit], hasStairs: true)
        #expect(CoMasterDirector.phase(of: step, in: situation) == .exploring)
        #expect(CoMasterDirector.choices(for: step, in: situation) == [
            .room(exit), .stairs, .option(CoMasterTree.Option(label: "Go 0", targetId: goTarget))
        ])
        #expect(CoMasterDirector.choices(for: node(map: true, go: 0), in: CoMasterSituation(mapIsEntered: true)) == [.finish])
    }

    @Test("What the party can do in a free room comes before the doors; with creatures alive nothing but the fight is offered")
    func roomActions() {
        let step = node(map: true, go: 1)
        let doorId = UUID()
        let exit = CoMasterRoomExit(doorId: doorId, roomName: "Hall")
        let actions: [CoMasterRoomAction] = [.search, .gamble(label: "Pick the lock"), .listen(doorId: doorId, roomName: "Hall")]
        let free = CoMasterSituation(roomActions: actions, mapIsEntered: true, exits: [exit])
        #expect(CoMasterDirector.choices(for: step, in: free).prefix(4) == [
            .act(.search), .act(.gamble(label: "Pick the lock")),
            .act(.listen(doorId: doorId, roomName: "Hall")), .room(exit)
        ])
        let held = CoMasterSituation(roomActions: actions, mapIsEntered: true, foesInPartyRoom: ["Goblin"], exits: [exit])
        #expect(CoMasterDirector.choices(for: step, in: held) == [.startBattle])
    }

    @Test("A question is offered until the party has been where it leads, a check until it was rolled")
    func questionsAndChecks() {
        let answer = UUID(), opened = UUID(), caught = UUID()
        let question = CoMasterTree.Option(label: "Who took it?", targetId: answer, kind: .question)
        let success = CoMasterTree.Option(label: "It opens", targetId: opened)
        let failure = CoMasterTree.Option(label: "The guards hear you", targetId: caught)
        var step = node(map: false, go: 1)
        step.options.insert(question, at: 0)
        step.checks = [CoMasterTree.Check(title: "Pick Lock: hard", success: success, failure: failure)]

        var situation = CoMasterSituation()
        let go = CoMasterChoice.option(step.options[1])
        #expect(CoMasterDirector.choices(for: step, in: situation) == [
            .check(title: "Pick Lock: hard", isSuccess: true, option: success),
            .check(title: "Pick Lock: hard", isSuccess: false, option: failure)
        ], "the roll is the only choice")
        #expect(CoMasterDirector.choices(for: step, in: situation).compactMap(\.rollTitle) == ["Pick Lock: hard", "Pick Lock: hard"])

        // Where an outcome leads says nothing: the check was never rolled.
        situation.visitedIds = [answer, caught]
        #expect(CoMasterDirector.choices(for: step, in: situation).compactMap(\.rollTitle).count == 2)

        situation.rolledChecks = ["Pick Lock: hard"]
        #expect(CoMasterDirector.choices(for: step, in: situation) == [go], "the question was asked")
    }

    @Test("A risk the party takes and sleepers in the room leave nothing but the roll")
    func rollsStandAlone() {
        let step = node(map: true, go: 1, retreat: 1)
        let exit = CoMasterRoomExit(doorId: UUID(), roomName: "Hall")
        let risk = CoMasterSituation(
            roomActions: [.search, .gamble(label: "Climb")], mapIsEntered: true, exits: [exit], riskUnderway: "Climb"
        )
        #expect(CoMasterDirector.choices(for: step, in: risk) == [
            .risk(label: "Climb", isSuccess: true), .risk(label: "Climb", isSuccess: false)
        ])
        let asleep = CoMasterSituation(mapIsEntered: true, foesInPartyRoom: ["Goblin"], exits: [exit], sleepRoll: "Stealth: hard")
        #expect(CoMasterDirector.phase(of: step, in: asleep) == .sleepers(["Goblin"]))
        #expect(CoMasterDirector.choices(for: step, in: asleep) == [
            .sneak(title: "Stealth: hard", isSuccess: true), .sneak(title: "Stealth: hard", isSuccess: false)
        ])
    }

    @Test("Every choice has its own id")
    func ids() {
        let choices: [CoMasterChoice] = [
            .enterMap, .startBattle, .endBattle, .stairs, .finish,
            .option(CoMasterTree.Option(label: "A", targetId: goTarget)),
            .option(CoMasterTree.Option(label: "A", targetId: goTarget, kind: .retreat)),
            .room(CoMasterRoomExit(doorId: UUID(), roomName: "A")), .room(CoMasterRoomExit(doorId: UUID(), roomName: "A"))
        ]
        #expect(Set(choices.map(\.id)).count == choices.count)
    }

    @Test("A running battle holds the party; creatures next door hold the door")
    func passage() {
        #expect(CoMasterDirector.passage(battleIsRunning: true, lockedByFoes: false) == .battleRunning)
        #expect(CoMasterDirector.passage(battleIsRunning: true, lockedByFoes: true) == .battleRunning)
        #expect(CoMasterDirector.passage(battleIsRunning: false, lockedByFoes: true) == .blockedByFoes)
        #expect(CoMasterDirector.passage(battleIsRunning: false, lockedByFoes: false) == .allowed)
    }
}
