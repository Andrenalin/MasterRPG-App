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
        rules(of: .creation)
    }

    /// The Rules tagged `level-up`, the tag "New Rule from PDF" gives that chapter.
    func levelUpRules() -> [CharacterCreationRuleChoice] {
        rules(of: .levelUp)
    }

    func lists() -> [CharacterCreationRuleChoice] {
        guard let root else { return [] }
        return root.itemController.itemDataModel.items
            .compactMap { root.itemController.itemSync(for: $0) }
            .filter { rule in
                !rule.isFolder && !rule.isHidden && rule.entries.contains { $0.step?.kind == .listEntry }
            }
            .map { CharacterCreationRuleChoice(id: $0.id, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func list(_ ruleId: UUID) -> CharacterRuleList? {
        guard let rule = root?.itemController.itemSync(for: ruleId, noGame: true), !rule.isHidden else { return nil }
        return CharacterRuleList(
            id: rule.id, name: rule.name,
            entries: rule.entries.compactMap { entry in
                guard let step = entry.step, step.kind == .listEntry else { return nil }
                return CharacterRuleList.Entry(
                    id: entry.id, name: entry.name, text: entry.content, requirements: step.requirements
                )
            }
        )
    }

    func createList(name: String) -> UUID? {
        guard let root else { return nil }
        let rule = RuleModel(id: UUID(), name: name, tags: ["list"])
        root.itemController.replaceImportedModel(model: rule, isInsert: true, forceSave: true)
        return rule.id
    }

    private func rules(of kind: RulePdfChapterKind) -> [CharacterCreationRuleChoice] {
        guard let root else { return [] }
        return root.itemController.itemDataModel.items
            .compactMap { root.itemController.itemSync(for: $0) }
            .filter { !$0.isFolder && !$0.isHidden && kind.isTagged(in: $0.tags) }
            .map { CharacterCreationRuleChoice(id: $0.id, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func creationRule(_ ruleId: UUID) -> CharacterCreationRule? {
        // A Rule of an older package or device still has its steps as lines.
        root?.readStepLines(of: ruleId)
        guard let rule = root?.itemController.itemSync(for: ruleId, noGame: true), !rule.isHidden else { return nil }
        return Self.creationRule(rule)
    }

    static func creationRule(_ rule: RuleModel) -> CharacterCreationRule {
        CharacterCreationRule(
            id: rule.id, name: rule.name,
            steps: rule.entries.map {
                CharacterCreationRule.Step(id: $0.id, title: $0.name, text: $0.content, step: $0.step, parentId: $0.parentId)
            }
        )
    }

    func saveSteps(_ steps: [CharacterCreationRule.Step], ruleId: UUID) {
        guard let root, let rule = root.editController.editModel(for: ruleId) else { return }
        let existing = Dictionary(rule.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parents = Set(steps.compactMap(\.parentId))
        let entries = steps.map { step in
            var entry = existing[step.id] ?? RuleEntryModel(id: step.id, name: step.title, content: step.text)
            if entry.name != step.title { entry.name = step.title }
            if entry.content != step.text { entry.content = step.text }
            if entry.step != step.step { entry.step = step.step }
            entry.parentId = step.parentId
            // The tree of the sheet hangs entries under groups only.
            if parents.contains(step.id), entry.kind != .group { entry.kind = .group }
            return entry
        }
        guard entries != rule.entries else { return }
        // The links of removed entries go with them: they are steps, not places other items point at.
        rule.entries = entries
        root.editController.save(
            updated: rule, message: String(localized: "Change Rule Steps", bundle: .ruleModule), forceSave: true
        )
    }
}

extension RuleRootModel {
    /// The editor behind the step list of a Rule view. Unlike the Rules a Character is made with, a hidden one is
    /// edited too.
    func stepEditorModel(for ruleId: UUID) -> CharacterRuleStepEditorModel {
        let provider = RuleCharacterRuleProvider(root: self)
        return CharacterRuleStepEditorModel(
            ruleId: ruleId, characterRoot: characterRoot,
            rule: { [weak self] ruleId in
                self?.itemController.itemSync(for: ruleId, noGame: true).map(RuleCharacterRuleProvider.creationRule)
            },
            // The provider holds the root weakly; the closure keeps the provider.
            save: { provider.saveSteps($0, ruleId: $1) }
        )
    }
}

#endif
