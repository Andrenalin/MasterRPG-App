// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Observation
import PdfRPG

/// The review of "Apply Character Sheet…": the list Rules of the Rule's system with how each writes onto a Character.
/// Applying changes the lists' entries, the steps of the system's creation and level-up Rules, and the blueprint.
@MainActor @Observable
final class CharacterRuleSheetApplyModel {
    struct Row: Identifiable {
        var id: UUID
        var name: String
        var isOn: Bool
        var plan: CharacterRuleListPlan
        /// Whether a step of the Rules chooses from such a list, or gets one; without, only the list changes.
        var isTaken = true
    }

    init?(ruleId: UUID, characterRoot: CharacterRootModel) {
        guard let provider = characterRoot.ruleProvider else { return nil }
        self.characterRoot = characterRoot
        self.provider = provider
        let creation = provider.creationRules()
        let levelUp = provider.levelUpRules()
        let folderId = (creation + levelUp).first { $0.id == ruleId }?.folderId
        creationIds = creation.filter { $0.id == ruleId || $0.folderId == folderId }.map(\.id)
        levelUpIds = levelUp.filter { $0.id == ruleId || $0.folderId == folderId }.map(\.id)
        // The lists of the system, and those made beside a folder of their own ("New Rules from Table…").
        let lists = provider.lists()
            .filter { $0.folderId == folderId || $0.folderId == nil }
            .compactMap { provider.list($0.id) }
        for list in lists {
            let entries = list.entries.map { entry in
                (name: entry.name.withoutLink(), text: Self.typed(entry.text, characterRoot: characterRoot))
            }
            self.entries[list.id] = entries
        }
        // The lists hold mostly links and values: the prose of the Rules says which language the book is in.
        let prose = (creationIds + levelUpIds).compactMap { provider.creationRule($0) }.flatMap { $0.steps.map(\.text) }
            + lists.flatMap { $0.entries.map(\.text) }
        language = CharacterRuleSheetRewrite.language(of: prose.map { $0.withoutLink() } + lists.map(\.name))
        // Creation gets a step for weapons and armor; talents and spells need one that chooses them.
        var taken: Set<CharacterRuleListPlan.Kind> = creationIds.isEmpty ? [] : [.weapons, .armor]
        for rule in (creationIds + levelUpIds).compactMap({ provider.creationRule($0) }) {
            let tableName = tableNames(of: rule)
            taken.formUnion(rule.steps.compactMap { $0.step.flatMap { CharacterRuleSheetRewrite.kind(of: $0, tableName: tableName) } })
        }
        // Lists of anything else, such as classes or peoples, change no step.
        rows = lists.compactMap { list in
            let plan = proposal(for: list.id, name: list.name)
            guard plan.kind != .other else { return nil }
            return Row(id: list.id, name: list.name, isOn: true, plan: plan, isTaken: taken.contains(plan.kind))
        }
    }

    /// The names of the Tables and lists the steps of `rule` link, by their link.
    private func tableNames(of rule: CharacterCreationRule) -> (String) -> String? {
        let names = Dictionary(
            characterRoot.ruleTables(of: rule).map { (CharacterRuleTable.key(of: $0.link), $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        return { names[CharacterRuleTable.key(of: $0)] }
    }

    var rows: [Row] = []
    /// What the chosen sheet says.
    var hints = CharacterRuleSheetHints() {
        didSet {
            guard hints != oldValue else { return }
            for index in rows.indices {
                rows[index].plan = proposal(for: rows[index].id, name: rows[index].name)
            }
        }
    }

    var canApply: Bool { rows.contains(where: \.isOn) && !(creationIds.isEmpty && levelUpIds.isEmpty) }

    @ObservationIgnored private let characterRoot: CharacterRootModel
    @ObservationIgnored private let provider: any CharacterCreationRuleProviding
    @ObservationIgnored private var entries: [UUID: [(name: String, text: String)]] = [:]
    private let creationIds: [UUID]
    private let levelUpIds: [UUID]
    private let language: String

    private func proposal(for listId: UUID, name: String) -> CharacterRuleListPlan {
        CharacterRuleListPlan.proposed(listName: name, entries: entries[listId] ?? [], hints: hints, language: language)
    }

    /// The text of a list entry with the type its Table row names ("Zielzauber, Heiler 10: …"), which an import of
    /// before did not keep.
    private static func typed(_ text: String, characterRoot: CharacterRootModel) -> String {
        let values = CharacterRuleRun.values(in: text)
        guard values["type"] == nil, values["typ"] == nil,
              let link = LinkReplaceController.links(for: text).first(where: { $0.module == .table }),
              let entryId = link.entryId, let table = characterRoot.ruleTable(link.itemId, link: link.originalMarkDown),
              let row = table.rows.first(where: { table.entryIds[$0.name.lowercased()] == entryId }),
              let type = CharacterRuleRowValues.header(of: row.content)?.header.type, !type.isEmpty else { return text }
        return [text, "\(String(localized: "Type", bundle: .module)): \(type)"].joined(separator: "\n")
    }

    func apply() {
        let chosen = rows.filter(\.isOn)
        guard !chosen.isEmpty else { return }
        var lists: [CharacterRuleSheetRewrite.List] = []
        let rules = (creationIds + levelUpIds).compactMap { provider.creationRule($0) }
        let classValue = rules.lazy.compactMap { CharacterRuleSheetRewrite.classValue(of: $0.steps) }.first
            ?? CharacterRuleListPlan.Words(language: language).classValue
        let options = rules.flatMap { rule in
            let tables = characterRoot.ruleTables(of: rule)
            return CharacterRuleSheetRewrite.classOptions(of: rule.steps) { link in
                let key = CharacterRuleTable.key(of: link)
                return tables.first { CharacterRuleTable.key(of: $0.link) == key }
                    .map { CharacterRuleRun.rows(of: $0).map { $0.value.withoutLink() } } ?? []
            }
        }
        for row in chosen {
            guard let rule = provider.creationRule(row.id) else { continue }
            let completed = Dictionary(
                (entries[row.id] ?? []).map { ($0.name.lowercased(), row.plan.completing(text: $0.text, name: $0.name, language: language)) },
                uniquingKeysWith: { first, _ in first }
            )
            let steps = rule.steps.map { step in
                var step = step
                guard var entry = step.step, entry.kind == .listEntry else { return step }
                entry.requirements = CharacterRuleSheetRewrite.renaming(
                    entry.requirements, classValue: classValue, options: options
                )
                step.step = entry
                if let text = completed[step.title.withoutLink().lowercased()] { step.text = text }
                return step
            }
            provider.saveSteps(steps, ruleId: row.id)
            lists.append(.init(link: LinkBuilder.markdown(name: row.name, module: .rule, itemId: row.id), plan: row.plan))
        }
        for (ruleId, isCreation) in creationIds.map({ ($0, true) }) + levelUpIds.map({ ($0, false) }) {
            guard let rule = provider.creationRule(ruleId) else { continue }
            let steps = CharacterRuleSheetRewrite.steps(
                rule.steps, lists: lists, isCreation: isCreation, language: language, tableName: tableNames(of: rule)
            )
            guard steps != rule.steps else { continue }
            provider.saveSteps(steps, ruleId: ruleId)
            if isCreation {
                let groups = steps.compactMap(\.step).filter { $0.kind == .write }.map(\.name)
                characterRoot.addGroups(groups, toBlueprintOf: ruleId)
            }
        }
    }
}

extension CharacterRootModel {
    /// Gives the blueprint of the creation Rule the groups it lacks.
    @MainActor
    func addGroups(_ names: [String], toBlueprintOf ruleId: UUID) {
        guard let blueprintId = namedBlueprint(ofRule: ruleId),
              let model = editController.editModel(for: blueprintId) else { return }
        var models = [model]
            + model.entries.compactMap(\.valueId).compactMap { editController.editModel(for: $0) }
        let count = models.count
        for name in names where !Self.hasGroup(name, in: models) {
            Self.addGroup(named: name, id: UUID(), entryId: UUID(), to: &models)
        }
        guard models.count > count else { return }
        for group in models.dropFirst(count) {
            itemController.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        }
        editController.save(updated: model, message: String(localized: "Apply Character Sheet", bundle: .module), forceSave: true)
    }

    /// What the character sheet `pdfId` says about the groups and values of its system.
    @MainActor
    public func ruleSheetHints(pdfId: UUID) async throws -> CharacterRuleSheetHints {
        CharacterRuleSheetHints(pairs: try await pdfRoot.sourceContent(for: pdfId).pairs)
    }
}

#endif
