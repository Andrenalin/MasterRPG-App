// @copyright André Trettin

import Foundation

/// The level and body height of a Character, as its header editor shows and changes them.
public struct CharacterTraits: Equatable, Sendable {
    public static let levelRange = 1...AdventurePartyFacts.maximumLevel

    public init(level: Int, bodyHeight: String) {
        self.level = level
        self.bodyHeight = bodyHeight
    }

    public var level: Int
    /// Centimeters ("175"), a range ("155-200") or a size word ("Large").
    public var bodyHeight: String
}

/// An item that has a level and a body height: a Character.
@MainActor
public protocol CharacterTraitsModel: AnyObject {
    var traits: CharacterTraits { get }
}

/// An edit controller that saves them.
@MainActor
public protocol CharacterTraitsEditable {
    func updateTraits(_ traits: CharacterTraits, itemId: UUID, forceSave: Bool)
}
