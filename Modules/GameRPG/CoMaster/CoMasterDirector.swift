// @copyright André Trettin

import Foundation

// The story of a Co-Master game as a small state machine: where the party is in the story, what the co-master is told to do next
// and which buttons the panel offers. Pure; the game fills `CoMasterSituation` from the live map and applies the actions.

/// Where the party is in the story.
enum CoMasterStage: Equatable, Sendable {
    /// The co-master reads the introduction aloud.
    case intro
    /// The place with this number (from 0).
    case place(Int)
    /// The co-master reads the ending aloud.
    case ending
    case finished
}

/// What the game knows right now, as far as the story needs it.
struct CoMasterSituation: Equatable, Sendable {
    var stage: CoMasterStage = .intro
    /// The map of the current place is shared and the party stands on it.
    var placeEntered = false
    /// A battle is running.
    var battleIsRunning = false
    /// The names of the living creatures in the room the party stands in (alive, shown or not).
    var foesInPartyRoom: [String] = []
    /// The living creatures of all floors of the current place.
    var livingFoesInPlace = 0
}

/// What the co-master is told to do.
enum CoMasterOrder: Equatable, Sendable {
    case readIntro
    case enterPlace(Int)
    /// Creatures stand in the room the party entered: start the battle.
    case startBattle(foes: [String])
    /// The battle runs. `allDown` when no creature of it is alive: end it.
    case fight(allDown: Bool)
    /// Ask the party where it goes: open a door, take the stairs.
    case explore
    /// No creature of the place is left.
    case placeCleared(isLast: Bool)
    case readEnding
    case finished
}

enum CoMasterAction: Equatable, Sendable {
    /// After the intro: the party takes the adventure.
    case beginAdventure
    /// Shares the map of the place and shows its first room.
    case enterPlace
    case startBattle
    case endBattle
    /// Done with this place, cleared or not: on to the next place, or the ending.
    case leavePlace
    case finish
}

enum CoMasterDirector {
    /// The order for the situation. A running battle comes before everything else of a place; creatures in the room start one.
    static func order(for situation: CoMasterSituation, placeCount: Int) -> CoMasterOrder {
        switch situation.stage {
        case .intro: return .readIntro
        case .ending: return .readEnding
        case .finished: return .finished
        case .place(let index):
            if !situation.placeEntered { return .enterPlace(index) }
            if situation.battleIsRunning { return .fight(allDown: situation.foesInPartyRoom.isEmpty) }
            if !situation.foesInPartyRoom.isEmpty { return .startBattle(foes: situation.foesInPartyRoom) }
            if situation.livingFoesInPlace == 0 { return .placeCleared(isLast: index >= placeCount - 1) }
            return .explore
        }
    }

    /// The buttons of an order. Leaving the place is offered while exploring too, for a group that has had enough; never in a battle.
    static func actions(for order: CoMasterOrder) -> [CoMasterAction] {
        switch order {
        case .readIntro: [.beginAdventure]
        case .enterPlace: [.enterPlace]
        case .startBattle: [.startBattle]
        case .fight(let allDown): allDown ? [.endBattle] : []
        case .explore: [.leavePlace]
        case .placeCleared: [.leavePlace]
        case .readEnding: [.finish]
        case .finished: []
        }
    }

    /// The stage and the place flag after an action. An action that does not fit the stage changes nothing.
    static func apply(_ action: CoMasterAction, to situation: CoMasterSituation, placeCount: Int) -> CoMasterSituation {
        var next = situation
        switch (action, situation.stage) {
        case (.beginAdventure, .intro):
            next.stage = placeCount > 0 ? .place(0) : .ending
            next.placeEntered = false
        case (.enterPlace, .place):
            next.placeEntered = true
        case (.startBattle, .place):
            next.battleIsRunning = true
        case (.endBattle, .place):
            next.battleIsRunning = false
        case (.leavePlace, .place(let index)):
            next.battleIsRunning = false
            next.placeEntered = false
            next.stage = index + 1 < placeCount ? .place(index + 1) : .ending
        case (.finish, .ending):
            next.stage = .finished
        default:
            break
        }
        return next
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
