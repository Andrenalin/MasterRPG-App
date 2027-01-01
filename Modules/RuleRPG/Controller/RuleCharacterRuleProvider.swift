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
            .map { CharacterCreationRuleChoice(id: $0.id, name: $0.name, folderId: $0.parentId) }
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

    /// A folder of the Table's name with a Rule for each row, and beside the folder the list Rule that links them. A folder
    /// and a list there are keep what they have.
    func importTable(_ table: CharacterRuleTableImport) {
        guard let root, !table.entries.isEmpty else { return }
        let folderId = folder(named: table.name, root: root)
        // A Rule of the row's name in the folder is linked instead of made a second time.
        var rules: [String: UUID] = [:]
        for id in root.itemController.itemDataModel.items {
            guard let rule = root.itemController.itemSync(for: id), rule.parentId == folderId, !rule.isHidden else { continue }
            rules[rule.name.lowercased()] = rule.id
        }
        let steps = table.entries.map { entry in
            let id = rules[entry.name.lowercased()] ?? makeRule(of: entry, table: table.name, folderId: folderId, root: root)
            let link = LinkBuilder.markdown(name: entry.name, module: .rule, itemId: id)
            let lines = [link] + entry.values.map { "\($0.name): \($0.value)" }
            return CharacterCreationRule.Step(
                id: UUID(), title: entry.name, text: lines.joined(separator: "\n"),
                step: RuleStep(kind: .listEntry, requirements: entry.requirements)
            )
        }
        let list = table.listId.flatMap { creationRule($0) }
        let listId = list?.id ?? makeList(named: table.name, root: root)
        saveSteps((list?.steps ?? []) + steps, ruleId: listId)
        Task { await root.itemController.save() }
    }

    /// The folder of the top level of that name, made when there is none.
    private func folder(named name: String, root: RuleRootModel) -> UUID {
        let found = root.itemController.itemDataModel.items
            .compactMap { root.itemController.itemSync(for: $0) }
            .first { rule in
                rule.isFolder && !rule.isHidden && rule.parentId == nil
                    && rule.name.localizedCaseInsensitiveCompare(name) == .orderedSame
            }
        if let found { return found.id }
        let folder = RuleModel(id: UUID(), name: name, category: .folder)
        root.itemController.replaceImportedModel(model: folder, isInsert: true, forceSave: true)
        return folder.id
    }

    /// The Rule of one row, without a description: a "Set a Value" step named after the Table that holds the link to the
    /// row, then one for each value.
    private func makeRule(
        of entry: CharacterRuleTableImport.Entry, table: String, folderId: UUID, root: RuleRootModel
    ) -> UUID {
        let source = entry.tableLink.map { [CharacterRuleTableImport.Value(name: table, value: $0)] } ?? []
        let rule = RuleModel(
            id: UUID(), name: entry.name,
            entries: (source + entry.values).map {
                RuleEntryModel(
                    id: UUID(), name: $0.name, content: $0.value, kind: .value,
                    step: RuleStep(kind: .set, name: $0.name, expression: $0.value)
                )
            }
        )
        root.itemController.replaceImportedModel(model: rule, isInsert: true, forceSave: true)
        root.editController.addItem(itemId: rule.id, parentId: folderId)
        return rule.id
    }

    private func makeList(named name: String, root: RuleRootModel) -> UUID {
        let rule = RuleModel(id: UUID(), name: name, tags: ["list"])
        root.itemController.replaceImportedModel(model: rule, isInsert: true, forceSave: true)
        return rule.id
    }

    private func rules(of kind: RulePdfChapterKind) -> [CharacterCreationRuleChoice] {
        guard let root else { return [] }
        return root.itemController.itemDataModel.items
            .compactMap { root.itemController.itemSync(for: $0) }
            .filter { !$0.isFolder && !$0.isHidden && kind.isTagged(in: $0.tags) }
            .map { CharacterCreationRuleChoice(id: $0.id, name: $0.name, folderId: $0.parentId) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func creationRule(_ ruleId: UUID) -> CharacterCreationRule? {
        // A Rule of an older package or device still has its steps as lines.
        root?.readStepLines(of: ruleId)
        guard let rule = root?.itemController.itemSync(for: ruleId, noGame: true), !rule.isHidden else { return nil }
        var result = Self.creationRule(rule)
        result.folderName = rule.parentId.flatMap { root?.itemController.itemSync(for: $0, noGame: true)?.name }
        return result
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
