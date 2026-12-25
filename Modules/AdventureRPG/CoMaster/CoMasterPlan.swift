// @copyright André Trettin

#if !os(tvOS)

import Foundation

// What a Co-Master game asks for besides the questions of the Adventure generator: how long it should take and who plays.
// Foes get no generated stat values, only a level: Characters of the library keep their own.

/// The players of a Co-Master game: how many there are and their level. The number of players scales how many foes stand in a
/// room, the level which creatures are offered and how many of a much stronger one.
struct CoMasterParty: Equatable, Sendable {
    static let playerRange = 1...8
    static let levelRange = 1...20

    var players = 4
    var level = 1

    /// The same party with both numbers inside their ranges.
    var clamped: CoMasterParty {
        CoMasterParty(
            players: min(max(players, Self.playerRange.lowerBound), Self.playerRange.upperBound),
            level: min(max(level, Self.levelRange.lowerBound), Self.levelRange.upperBound)
        )
    }
}

/// How much story lies between the places: conversations, checks, events on the road.
enum CoMasterStoryAmount: Int, CaseIterable, Identifiable, Sendable {
    case less, medium, huge

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .less: LocalizedStringResource("Less", bundle: .module)
        case .medium: LocalizedStringResource("Medium", bundle: .module)
        case .huge: LocalizedStringResource("Huge", bundle: .module)
        }
    }
}

/// The questions only a Co-Master game asks.
struct CoMasterSettings: Equatable, Sendable {
    var hours = 2
    var party = CoMasterParty()
    var story = CoMasterStoryAmount.medium
}

/// How the hours of play become places and rooms.
enum CoMasterPlan {
    static let hoursRange = 1...6

    struct Shape: Equatable, Sendable {
        var places: Int
        var size: AdventureGeneratorSize
    }

    /// 1 h: one small place, 2 h: two medium, 3 h: three medium, 4 h: three large, 5 h: four large, 6 h: five large.
    static func shape(forHours hours: Int) -> Shape {
        switch min(max(hours, hoursRange.lowerBound), hoursRange.upperBound) {
        case 1: Shape(places: 1, size: .small)
        case 2: Shape(places: 2, size: .medium)
        case 3: Shape(places: 3, size: .medium)
        case 4: Shape(places: 3, size: .large)
        case 5: Shape(places: 4, size: .large)
        default: Shape(places: 5, size: .large)
        }
    }

    /// The most creatures of one kind that stand in a room, for the party and the danger: the writing model asks for what fits
    /// the story, the party decides what it can take. At least one, so no room the model filled is left empty.
    static func creatureLimit(party: CoMasterParty, danger: AdventureGeneratorDanger) -> Int {
        let players = Double(party.clamped.players)
        let factor: Double = switch danger {
        case .easy: 0.5
        case .moderate: 0.75
        case .dangerous: 1
        case .deadly: 1.5
        }
        return max(1, Int((players * factor).rounded(.up)))
    }

    /// The level a creature has above the party to count as two.
    static let strongCreatureLevels = 3

    /// The most of one creature of `level` in a room: half as many of one that is much stronger than the party. A creature
    /// without a level of its own (`nil`) keeps the limit of the party's size.
    static func creatureLimit(_ limit: Int, level: Int?, partyLevel: Int) -> Int {
        guard limit != .max, let level, level - partyLevel >= strongCreatureLevels else { return limit }
        return max(1, limit / 2)
    }
}

#endif
