// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// A Rule on creating a Character, as the generator needs it: its steps as text. The action lines stand in the text.
public struct CharacterCreationRule: Sendable, Equatable, Identifiable {
    public struct Step: Sendable, Equatable, Identifiable {
        public var id: UUID
        public var title: String
        public var text: String

        public init(id: UUID, title: String, text: String) {
            self.id = id
            self.title = title
            self.text = text
        }
    }

    public var id: UUID
    public var name: String
    public var steps: [Step]

    public init(id: UUID, name: String, steps: [Step]) {
        self.id = id
        self.name = name
        self.steps = steps
    }
}

public struct CharacterCreationRuleChoice: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

/// Where the Character generator gets its Rules from. The Rule module depends on this one, so it hands itself in.
@MainActor
public protocol CharacterCreationRuleProviding: AnyObject {
    /// The Rules tagged for creating a Character, by name.
    func creationRules() -> [CharacterCreationRuleChoice]
    func creationRule(_ ruleId: UUID) -> CharacterCreationRule?
    /// Writes the action lines of the steps given: they take the place of the ones a step has, under its words.
    func saveActionLines(_ lines: [UUID: [String]], ruleId: UUID)
    /// The Rules tagged for raising a level, by name.
    func levelUpRules() -> [CharacterCreationRuleChoice]
}

public extension CharacterCreationRuleProviding {
    func levelUpRules() -> [CharacterCreationRuleChoice] { [] }
}

#endif
