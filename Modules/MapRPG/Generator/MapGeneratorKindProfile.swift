// @copyright André Trettin

import Foundation

struct MapGeneratorKindTraits: OptionSet, Hashable, Sendable {
    let rawValue: Int

    /// A hall, a stair: it joins rooms and is not one of the rooms the game master asked for.
    static let circulation = MapGeneratorKindTraits(rawValue: 1 << 0)
    /// A stair: drawn with steps and joined to the floor above or below.
    static let stairs = MapGeneratorKindTraits(rawValue: 1 << 1)
    /// No other room is reached through it.
    static let deadEnd = MapGeneratorKindTraits(rawValue: 1 << 2)
    /// Water stands on its floor.
    static let wet = MapGeneratorKindTraits(rawValue: 1 << 3)
    /// A room without windows in the outer wall.
    static let noWindows = MapGeneratorKindTraits(rawValue: 1 << 4)
    /// In a building with several floors, the room is on an upper floor.
    static let upper = MapGeneratorKindTraits(rawValue: 1 << 5)
    /// In a building with three floors, the room is below the ground.
    static let below = MapGeneratorKindTraits(rawValue: 1 << 6)
    /// A small room that opens to the room it is next to, not to the hall.
    static let annex = MapGeneratorKindTraits(rawValue: 1 << 7)
    /// Open to the outside: no wall around it, like a terrace.
    static let open = MapGeneratorKindTraits(rawValue: 1 << 8)
}

/// What the generator knows about a kind of room.
struct MapGeneratorKindProfile: Sendable {
    var name: LocalizedStringResource
    /// The sentence the offline description starts with.
    var blurb: LocalizedStringResource
    /// The size in squares: along the hall, and across it.
    var width: ClosedRange<Int>
    var depth: ClosedRange<Int>
    /// How deep in the place the room lies: 0 at the entrance, 1 at the end.
    var progress: Double
    var traits: MapGeneratorKindTraits = []
    /// The kinds this room wants to be next to, or to be reached from.
    var near: [MapGeneratorKind] = []

    var isCirculation: Bool { traits.contains(.circulation) }
    var isDeadEnd: Bool { traits.contains(.deadEnd) }
}
