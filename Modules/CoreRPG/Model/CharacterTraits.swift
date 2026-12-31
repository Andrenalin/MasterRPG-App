// @copyright André Trettin

import Foundation

/// The level, body height and sight of a Character, as its view shows and changes them.
public struct CharacterTraits: Equatable, Sendable {
    public static let levelRange = 1...AdventurePartyFacts.maximumLevel

    public init(level: Int, bodyHeight: String, vision: CharacterVision = .normal) {
        self.level = level
        self.bodyHeight = bodyHeight
        self.vision = vision
    }

    public var level: Int
    /// Centimeters ("175"), a range ("155-200") or a size word ("Large").
    public var bodyHeight: String
    public var vision: CharacterVision
}
