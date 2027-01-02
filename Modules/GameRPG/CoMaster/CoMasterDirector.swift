// @copyright André Trettin

import AdventureRPG
import Foundation

// The decision tree of a Co-Master game as a small state machine: what the party can do in the step it is in. Pure; the game fills
// `CoMasterSituation` from the live map and carries out the choices.

/// A way out of the room the party stands in, through a door or an archway.
struct CoMasterRoomExit: Equatable, Sendable {
    /// What the party goes through.
    enum Way: Hashable, Sendable {
        case door(UUID)
        /// The gap the walls leave to the room with this id.
        case archway(roomId: UUID)
    }

    var way: Way
    var roomName: String

    init(doorId: UUID, roomName: String) {
        way = .door(doorId)
        self.roomName = roomName
    }

    init(archwayTo roomId: UUID, roomName: String) {
        way = .archway(roomId: roomId)
        self.roomName = roomName
    }
}

/// Something the party can do in the room it stands in besides leaving it: what the room's entry offers (see
/// `CoMasterRoomActions`) and the party has not done yet.
enum CoMasterRoomAction: Hashable, Sendable {
    case search
    case bodies
    /// A risk of the room; the players roll for it. The label is what the party tries.
    case gamble(label: String)
    /// Listening at a door of the room: the party hears what waits behind it.
    case listen(doorId: UUID, roomName: String)

    var id: String {
        switch self {
        case .search: "search"
        case .bodies: "bodies"
        case .gamble: "gamble"
        case .listen(let doorId, _): "listen-\(doorId)"
        }
    }
}

/// What the game knows right now, as far as the choices need it.
struct CoMasterSituation: Equatable, Sendable {
    /// What the party can still do in its room, when no creature of it is alive.
    var roomActions: [CoMasterRoomAction] = []
    /// The Map of the step is shared and the party stands on it.
    var mapIsEntered = false
    var battleIsRunning = false
    /// The names of the living creatures in the room the party stands in (alive, shown or not).
    var foesInPartyRoom: [String] = []
    /// The rooms the party may go to through a door of its room: no living creature holds the way.
    var exits: [CoMasterRoomExit] = []
    /// The room the party stands in leads to another floor.
    var hasStairs = false
    /// The Map of the step cannot be entered (deleted, not synced, no room in it): the story goes on without it.
    var isMapMissing = false
    /// The steps the party has been to: a question that led to one of them is not offered again.
    var visitedIds: Set<UUID> = []
    /// The checks of this step the party has rolled already.
    var rolledChecks: Set<String> = []
    /// What is rolled to get past the creatures of the party's room, while they are asleep and nobody has rolled.
    var sleepRoll: String?
    /// The risk of the room the party is taking right now.
    var riskUnderway: String?
}

/// Where the party is in a step.
enum CoMasterPhase: Equatable, Sendable {
    /// A step without a Map: read it, then choose.
    case reading
    /// A step with a Map the party has not entered yet.
    case arriving
    /// Creatures stand in the room: fight or flee.
    case foes([String])
    /// The creatures of the room are asleep: the players roll to get past them.
    case sleepers([String])
    /// The battle runs. `allDown` when no creature of it is alive: end it.
    case fight(allDown: Bool)
    /// The room is free: go through a door, up or down, or on with the story.
    case exploring
}

/// A button of the panel.
enum CoMasterChoice: Equatable, Sendable, Identifiable {
    case enterMap
    case startBattle
    case endBattle
    case stairs
    case finish
    /// A choice or a way out of the story.
    case option(CoMasterTree.Option)
    case room(CoMasterRoomExit)
    /// Search the room or its bodies, listen at a door, take a risk.
    case act(CoMasterRoomAction)
    /// How a check of the story ended, as the host says.
    case check(title: String, isSuccess: Bool, option: CoMasterTree.Option)
    /// How a risk of the room ended.
    case risk(label: String, isSuccess: Bool)
    /// Whether the party got past the sleeping creatures, as the host says.
    case sneak(title: String, isSuccess: Bool)

    var id: String {
        switch self {
        case .enterMap: "enterMap"
        case .startBattle: "startBattle"
        case .endBattle: "endBattle"
        case .stairs: "stairs"
        case .finish: "finish"
        case .option(let option): "option-\(option.targetId)-\(option.kind)-\(option.label)"
        case .room(let exit): "room-\(exit.way)"
        case .act(let action): "act-\(action.id)"
        case .check(let title, let isSuccess, let option): "check-\(title)-\(isSuccess)-\(option.targetId)-\(option.label)"
        case .risk(let label, let isSuccess): "risk-\(label)-\(isSuccess)"
        case .sneak(let title, let isSuccess): "sneak-\(title)-\(isSuccess)"
        }
    }

    /// What is rolled for this button: the buttons of one roll stand together under it.
    var rollTitle: String? {
        switch self {
        case .check(let title, _, _), .sneak(let title, _): title
        case .risk(let label, _): label
        case .enterMap, .startBattle, .endBattle, .stairs, .finish, .option, .room, .act: nil
        }
    }
}

enum CoMasterDirector {
    static func phase(of node: CoMasterTree.Node, in situation: CoMasterSituation) -> CoMasterPhase {
        guard node.hasMap, !situation.isMapMissing else { return .reading }
        if !situation.mapIsEntered { return .arriving }
        if situation.battleIsRunning { return .fight(allDown: situation.foesInPartyRoom.isEmpty) }
        if !situation.foesInPartyRoom.isEmpty {
            return situation.sleepRoll == nil ? .foes(situation.foesInPartyRoom) : .sleepers(situation.foesInPartyRoom)
        }
        return .exploring
    }

    /// The buttons of a step. Creatures in the room leave the fight and, where the story allows it, the way out; a battle leaves
    /// nothing but its end. A roll that is open is the only thing to choose. A step without a choice ends the story.
    static func choices(for node: CoMasterTree.Node, in situation: CoMasterSituation) -> [CoMasterChoice] {
        // The same button written twice is one button: two equal ids would confuse the list.
        var seen: Set<String> = []
        return writtenChoices(for: node, in: situation).filter { seen.insert($0.id).inserted }
    }

    private static func writtenChoices(for node: CoMasterTree.Node, in situation: CoMasterSituation) -> [CoMasterChoice] {
        func isNew(_ option: CoMasterTree.Option) -> Bool { !situation.visitedIds.contains(option.targetId) }
        let questions = node.options.filter { $0.kind == .question && isNew($0) }.map(CoMasterChoice.option)
        // A check is rolled once: coming back to the step, it is gone.
        // By what was rolled, not by where its outcomes lead: one may lead back here, or to a step the party knows.
        let checks = node.checks.filter { !situation.rolledChecks.contains($0.title) }.flatMap { check in
            [
                check.success.map { CoMasterChoice.check(title: check.title, isSuccess: true, option: $0) },
                check.failure.map { CoMasterChoice.check(title: check.title, isSuccess: false, option: $0) }
            ].compactMap { $0 }
        }
        let goes = node.options.filter { $0.kind == .go }.map(CoMasterChoice.option)
        let retreats = node.options.filter { $0.kind == .retreat }.map(CoMasterChoice.option)
        switch phase(of: node, in: situation) {
        case .reading:
            if !checks.isEmpty { return checks }
            // Without its Map there is no room to run from a fight in: the way out is offered here.
            let choices = questions + (situation.isMapMissing ? goes + retreats : goes)
            return choices.isEmpty ? [.finish] : choices
        case .arriving:
            return [.enterMap]
        case .fight(let allDown):
            return allDown ? [.endBattle] : []
        case .foes:
            return [.startBattle] + retreats
        case .sleepers:
            guard let roll = situation.sleepRoll else { return [] }
            return [.sneak(title: roll, isSuccess: true), .sneak(title: roll, isSuccess: false)]
        case .exploring:
            // A risk the party takes: how the roll of the players went, and nothing else. Then what the step asks to roll.
            if let label = situation.riskUnderway {
                return [.risk(label: label, isSuccess: true), .risk(label: label, isSuccess: false)]
            }
            if !checks.isEmpty { return checks }
            // What the party can do here comes first (search, then listen, then risk), then what the step asks, then where it
            // can go.
            var choices = situation.roomActions.map(CoMasterChoice.act)
            choices.append(contentsOf: questions)
            choices.append(contentsOf: situation.exits.map(CoMasterChoice.room))
            if situation.hasStairs { choices.append(.stairs) }
            choices.append(contentsOf: goes)
            if choices.isEmpty { choices.append(.finish) }
            return choices
        }
    }

    enum Passage: Equatable, Sendable {
        case allowed
        /// A battle is running: nobody leaves it.
        case battleRunning
        /// A shown room next to the door still holds living creatures.
        case blockedByFoes
    }

    /// Whether the party may pass a door or a staircase. `lockedByFoes` comes from `MapDoorRules.lockingRoom`.
    static func passage(battleIsRunning: Bool, lockedByFoes: Bool) -> Passage {
        if battleIsRunning { return .battleRunning }
        return lockedByFoes ? .blockedByFoes : .allowed
    }
}
