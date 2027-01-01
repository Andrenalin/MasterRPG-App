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
    /// The name of the folder the Rule is in: the game system it belongs to.
    public var folderName: String?

    public init(id: UUID, name: String, steps: [Step], folderName: String? = nil) {
        self.id = id
        self.name = name
        self.steps = steps
        self.folderName = folderName
    }
}

public struct CharacterCreationRuleChoice: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    /// The folder the Rule is in: the game system it belongs to.
    public var folderId: UUID?

    public init(id: UUID, name: String, folderId: UUID? = nil) {
        self.id = id
        self.name = name
        self.folderId = folderId
    }
}

public extension [CharacterCreationRuleChoice] {
    /// The Rules of the system of `rule`: those in its folder, or those in none when it is in none. All of them without a
    /// `rule`, which names no system.
    func ofSystem(of rule: CharacterCreationRuleChoice?) -> [CharacterCreationRuleChoice] {
        guard let rule else { return self }
        return filter { $0.folderId == rule.folderId }
    }
}

/// A list Rule ("Talente", "Zauber"): the entries a choice can take, each with who may take it.
public struct CharacterRuleList: Sendable, Equatable, Identifiable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public var id: UUID
        public var name: String
        /// The words of the entry; its lines "Name: Value" are the values a step can write.
        public var text: String
        public var requirements: [RuleStepRequirement]

        public init(id: UUID, name: String, text: String = "", requirements: [RuleStepRequirement] = []) {
            self.id = id
            self.name = name
            self.text = text
            self.requirements = requirements
        }
    }

    public var id: UUID
    public var name: String
    public var entries: [Entry]

    public init(id: UUID, name: String, entries: [Entry]) {
        self.id = id
        self.name = name
        self.entries = entries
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
    /// The Rules with list entries, by name.
    func lists() -> [CharacterCreationRuleChoice]
    func list(_ ruleId: UUID) -> CharacterRuleList?
    /// Saves the Rules of "New Rules from Table…": one for each row in a folder, and the list that links them.
    func importTable(_ table: CharacterRuleTableImport)
}

public extension CharacterCreationRuleProviding {
    func levelUpRules() -> [CharacterCreationRuleChoice] { [] }
    func lists() -> [CharacterCreationRuleChoice] { [] }
    func list(_ ruleId: UUID) -> CharacterRuleList? { nil }
    func importTable(_ table: CharacterRuleTableImport) {}
}

#endif
