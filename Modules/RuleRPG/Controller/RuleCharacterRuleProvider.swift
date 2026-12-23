// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG

/// Hands the Rules on creating a Character to the Character generator, and writes its action lines into them.
@MainActor
final class RuleCharacterRuleProvider: CharacterCreationRuleProviding {
    init(root: RuleRootModel) {
        self.root = root
    }

    private weak var root: RuleRootModel?

    /// The Rules tagged `character-creation`, the tag "New Rule from PDF" gives that chapter.
    func creationRules() -> [CharacterCreationRuleChoice] {
        rules(tagged: RulePdfChapterKind.creation.tag)
    }

    /// The Rules tagged `level-up`, the tag "New Rule from PDF" gives that chapter.
    func levelUpRules() -> [CharacterCreationRuleChoice] {
        rules(tagged: RulePdfChapterKind.levelUp.tag)
    }

    private func rules(tagged tag: String) -> [CharacterCreationRuleChoice] {
        guard let root else { return [] }
        return root.itemController.itemDataModel.items
            .compactMap { root.itemController.itemSync(for: $0) }
            .filter { !$0.isFolder && !$0.isHidden && $0.tags.contains(tag) }
            .map { CharacterCreationRuleChoice(id: $0.id, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func creationRule(_ ruleId: UUID) -> CharacterCreationRule? {
        guard let rule = root?.itemController.itemSync(for: ruleId, noGame: true), !rule.isHidden else { return nil }
        return CharacterCreationRule(
            id: rule.id, name: rule.name,
            steps: rule.entries.map { CharacterCreationRule.Step(id: $0.id, title: $0.name, text: $0.content) }
        )
    }

    func saveActionLines(_ lines: [UUID: [String]], ruleId: UUID) {
        guard let root, let rule = root.itemController.itemSync(for: ruleId, noGame: true) else { return }
        for entry in rule.entries {
            guard let new = lines[entry.id] else { continue }
            let words = entry.content.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).unicodeScalars.starts(with: "⚙".unicodeScalars) }
                .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let content = [words, new.joined(separator: "\n")].filter { !$0.isEmpty }.joined(separator: "\n\n")
            guard content != entry.content else { continue }
            root.editController.update(itemId: ruleId, entryId: entry.id, name: entry.name, content: content, forceSave: true)
        }
    }
}

#endif
