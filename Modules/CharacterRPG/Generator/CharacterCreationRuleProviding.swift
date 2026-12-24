// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// A Rule on creating a Character or raising its level, as the generator needs it: its entries with their words and their
/// typed steps.
public struct CharacterCreationRule: Sendable, Equatable, Identifiable {
    public struct Step: Sendable, Equatable, Identifiable {
        public var id: UUID
        public var title: String
        public var text: String
        public var step: RuleStep?
        public var parentId: UUID?

        public init(id: UUID, title: String, text: String, step: RuleStep? = nil, parentId: UUID? = nil) {
            self.id = id
            self.title = title
            self.text = text
            self.step = step
            self.parentId = parentId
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
    /// Writes the entries of the Rule as given: new ones are added, ones that are not in the list are removed.
    func saveSteps(_ steps: [CharacterCreationRule.Step], ruleId: UUID)
    /// The Rules tagged for raising a level, by name.
    func levelUpRules() -> [CharacterCreationRuleChoice]
}

public extension CharacterCreationRuleProviding {
    func levelUpRules() -> [CharacterCreationRuleChoice] { [] }
}

#endif
