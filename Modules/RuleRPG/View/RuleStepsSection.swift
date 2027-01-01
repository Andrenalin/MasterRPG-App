// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import SwiftUI

/// The sections of a Rule in its view: its steps, changed and sorted in place.
struct RuleSectionsView: View {
    let root: RuleRootModel
    let model: RuleModel

    var body: some View {
        RuleStepsSection(root: root, model: model)
        RuleStepListView(
            root: root, model: model, ancestors: [], title: String(localized: "Rule Sections", bundle: .ruleModule)
        )
    }
}

/// The steps of a Rule, and under a step the Rules it links, each with its steps again.
private struct RuleStepListView: View {
    let root: RuleRootModel
    let model: RuleModel
    /// The Rules this one is shown under; they are not opened again.
    let ancestors: Set<UUID>
    let title: String?

    @State private var editor: CharacterRuleStepEditorModel?

    var body: some View {
        Group {
            if let editor, editor.ruleId == model.id {
                CharacterRuleStepList(
                    model: editor, title: title, linkTypes: LinkRuleModuleTransferable.self,
                    onSelect: { root.selectedStep = ItemRowModel(itemId: model.id, entryId: $0, typeId: .rule) }
                ) { step in
                    let shown = ancestors.union([model.id])
                    ForEach(step.linkedRuleIds.filter { !shown.contains($0) }, id: \.self) { ruleId in
                        RuleLinkedStepsView(root: root, ruleId: ruleId, ancestors: shown)
                    }
                }
            } else {
                ProgressView()
            }
        }
        // A stack hands these to every row, and makes rows only as they come on screen: both must be safe to run
        // again.
        .onChange(of: model.id, initial: true) {
            guard editor?.ruleId != model.id else { return }
            if ancestors.isEmpty { root.selectedStep = nil }
            // A Rule of an older package or device still has its steps as lines.
            root.readStepLines(of: model.id)
            editor = root.stepEditorModel(for: model.id)
        }
        .onChange(of: model.entries, initial: true) {
            editor?.reload()
        }
    }
}

/// A Rule a step links, folded to its name until it is opened.
private struct RuleLinkedStepsView: View {
    let root: RuleRootModel
    let ruleId: UUID
    let ancestors: Set<UUID>

    @State private var isOpen = false

    var body: some View {
        if let rule = root.itemController.itemSync(for: ruleId, noGame: true), !rule.isFolder {
            Group {
                Button {
                    withAnimation { isOpen.toggle() }
                } label: {
                    Label {
                        Text(verbatim: rule.name)
                    } icon: {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .minimumHitArea()
                }
                .buttonStyle(.borderless)
                if isOpen {
                    RuleStepListView(root: root, model: rule, ancestors: ancestors, title: nil)
                }
            }
            .padding(.leading)
        }
    }
}

extension CharacterCreationRule.Step {
    /// The Rules this step links: in its words, or as a list it takes from.
    @MainActor var linkedRuleIds: [UUID] {
        let texts: [String] = [text] + (step?.tables.map(\.link) ?? [])
        var ids: [UUID] = []
        for text in texts {
            for link in LinkReplaceController.links(for: text)
            where link.module == .rule && link.entryId == nil && link.command == nil && !ids.contains(link.itemId) {
                ids.append(link.itemId)
            }
        }
        return ids
    }
}

/// The buttons for the steps of a Rule.
struct RuleStepsSection: View {
    let root: RuleRootModel
    let model: RuleModel

    /// A Rule of talents, spells or the like, that can be filled from a Table. An empty Rule can
    /// become one, unless its tag says that it creates a Character or raises a level.
    static func isList(_ model: RuleModel) -> Bool {
        isTaggedList(model) || model.entries.contains { $0.step?.kind == .listEntry }
            || model.entries.isEmpty && !isTaggedAsRunRule(model)
    }

    private static func isTaggedList(_ model: RuleModel) -> Bool {
        model.tags.contains { $0.caseInsensitiveCompare("list") == .orderedSame }
    }

    private static func isTaggedAsRunRule(_ model: RuleModel) -> Bool {
        RulePdfChapterKind.allCases.contains { $0.isTagged(in: model.tags) }
    }

    /// A Rule Characters are created with, with steps a blueprint can be made from.
    static func hasBlueprint(_ model: RuleModel) -> Bool {
        RulePdfChapterKind.creation.isTagged(in: model.tags)
            && model.entries.contains { $0.step.map { $0.kind != .blueprint && $0.kind != .group && $0.kind != .listEntry } == true }
    }

    var body: some View {
        if let characterRoot = root.characterRoot, Self.isList(model) || Self.isTaggedAsRunRule(model) {
            Section {
                if Self.isList(model) {
                    RuleListFillButton(characterRoot: characterRoot, ruleId: model.id)
                }
                if Self.isTaggedAsRunRule(model) {
                    RuleSheetApplyButton(characterRoot: characterRoot, ruleId: model.id)
                }
                if Self.hasBlueprint(model) {
                    RuleBlueprintButton(characterRoot: characterRoot, ruleId: model.id)
                }
            }
        }
    }
}

/// Lets a creation or level-up Rule take from the list Rules and write into the groups of a character sheet.
private struct RuleSheetApplyButton: View {
    let characterRoot: CharacterRootModel
    let ruleId: UUID

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label {
                Text("Apply Character Sheet…", bundle: .ruleModule)
            } icon: {
                Image(systemName: "person.text.rectangle")
            }
        }
        .sizedSheet(isPresented: $isPresented, idealSize: .panelSheet) {
            CharacterRuleSheetApplyView(characterRoot: characterRoot, ruleId: ruleId)
        }
    }
}

/// Adds the rows of a Table to a list Rule.
private struct RuleListFillButton: View {
    let characterRoot: CharacterRootModel
    let ruleId: UUID

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label {
                Text("Fill from Table…", bundle: .ruleModule)
            } icon: {
                Image(systemName: "tablecells.badge.ellipsis")
            }
        }
        .sizedSheet(isPresented: $isPresented, idealSize: .panelSheet) {
            CharacterRuleListFillSheet(characterRoot: characterRoot, ruleId: ruleId)
        }
    }
}

/// Opens the blueprint Character of a creation Rule, which is made first when the Rule has none yet.
private struct RuleBlueprintButton: View {
    let characterRoot: CharacterRootModel
    let ruleId: UUID

    @Environment(\.routeActions) private var routeActions

    var body: some View {
        VStack {
            Button {
                if let id = characterRoot.blueprintCharacter(ofRule: ruleId) { routeActions.routePage(.value, id, nil) }
            } label: {
                Label {
                    Text("Edit Blueprint", bundle: .ruleModule)
                } icon: {
                    Image(systemName: "person.crop.square")
                }
            }
            Text("Every Character made with this Rule is a copy of its blueprint. Change its entries, groups, formulas, dice and values to change the Characters.", bundle: .ruleModule)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

#Preview(traits: .mockData) {
    ScrollView {
        LazyVStack {
            RuleSectionsView(root: .preview, model: .preview)
        }
        .padding()
    }
}

#endif
