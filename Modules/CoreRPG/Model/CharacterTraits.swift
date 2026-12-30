// @copyright André Trettin

import Foundation

/// The level, body height and sight of a Character, as its header editor shows and changes them.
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

    /// `current` with what was changed from `initial` to these. An editor saves only that: a trait that changed
    /// elsewhere while it was open stays.
    public func applying(changesSince initial: Self, to current: Self) -> Self {
        Self(
            level: level != initial.level ? level : current.level,
            bodyHeight: bodyHeight != initial.bodyHeight ? bodyHeight : current.bodyHeight,
            vision: vision != initial.vision ? vision : current.vision
        )
    }
}

/// An item that has a level, a body height and a sight: a Character.
@MainActor
public protocol CharacterTraitsModel: AnyObject {
    var traits: CharacterTraits { get }
}

/// An edit controller that saves them.
@MainActor
public protocol CharacterTraitsEditable {
    func updateTraits(_ traits: CharacterTraits, itemId: UUID, forceSave: Bool)
}
