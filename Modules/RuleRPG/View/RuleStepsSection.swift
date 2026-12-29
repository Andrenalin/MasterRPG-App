// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import SwiftUI

/// The sections of a Rule in its view. A section that is a step shows what it does and opens the
/// step editor; the buttons of the steps stand above the list.
struct RuleSectionsView: View {
    let root: RuleRootModel
    let model: RuleModel

    @State private var editing: RuleStepEditing?

    var body: some View {
        RuleStepsSection(root: root, model: model, editing: $editing)
        if let sheetRootModel = root.editController.editorModel.sheetRootModel {
            SheetRootEditorView(
                root: root.rootController,
                sheetRootModel: sheetRootModel,
                headerTitle: String(localized: "Rule Sections", bundle: .ruleModule),
                linkTypes: LinkRuleModuleTransferable.self
            )
            .environment(\.sheetEntryNoteAction, noteAction)
        }
    }

    /// `nil` without the module that edits the steps.
    private var noteAction: (@MainActor (ItemRowModel) -> Void)? {
        guard root.characterRoot != nil else { return nil }
        return { entry in
            if entry.itemId == model.id, let stepId = entry.entryId { editing = RuleStepEditing(stepId: stepId) }
        }
    }
}

/// The buttons for the steps of a Rule, and the step editor.
struct RuleStepsSection: View {
    let root: RuleRootModel
    let model: RuleModel
    @Binding var editing: RuleStepEditing?

    /// Rules on creating a character or raising a level, any that has steps, and lists: those tagged `list`, and an empty
    /// Rule, which can become one.
    static func isShown(for model: RuleModel) -> Bool {
        model.entries.isEmpty || model.entries.contains { $0.step != nil } || isTaggedList(model)
            || isTaggedAsRunRule(model)
    }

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
        if let characterRoot = root.characterRoot, Self.isShown(for: model) {
            Section {
                Button {
                    editing = RuleStepEditing(stepId: nil)
                } label: {
                    Label {
                        Text("Edit Steps…", bundle: .ruleModule)
                    } icon: {
                        Image(systemName: "list.bullet.clipboard")
                    }
                }
                if Self.isList(model) {
                    RuleListFillButton(characterRoot: characterRoot, ruleId: model.id)
                }
                if Self.hasBlueprint(model) {
                    RuleBlueprintButton(characterRoot: characterRoot, ruleId: model.id)
                }
            }
            .sizedSheet(
                isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), idealSize: .panelSheet
            ) {
                if let editing {
                    CharacterRuleStepsEditorSheet(characterRoot: characterRoot, ruleId: model.id, stepId: editing.stepId)
                }
            }
        }
    }
}

struct RuleStepEditing: Equatable {
    var stepId: UUID?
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
    Form {
        RuleSectionsView(root: .preview, model: .preview)
    }
}

#endif
