// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import PdfRPG
import SwiftUI

/// Picks a filled character sheet among the PDFs, which proposes the groups and values.
struct CharacterRuleSheetPickerSection: View {
    let characterRoot: CharacterRootModel
    @Binding var hints: CharacterRuleSheetHints

    @State private var name = ""
    @State private var isReading = false
    @State private var failure: String?

    var body: some View {
        Section {
            NavigationLink {
                CharacterRuleSheetList(characterRoot: characterRoot) { pdfId in
                    Task { await read(pdfId) }
                }
            } label: {
                LabeledContent {
                    if isReading {
                        ProgressView()
                    } else {
                        Text(verbatim: name)
                    }
                } label: {
                    Text("Character Sheet", bundle: .module)
                }
            }
            if let failure {
                Text(verbatim: failure)
                    .foregroundStyle(.red)
            }
        } footer: {
            Text("A filled character sheet of this game proposes the groups, the columns and the values a spell or weapon is rolled with.", bundle: .module)
        }
    }

    private func read(_ pdfId: UUID) async {
        isReading = true
        failure = nil
        defer { isReading = false }
        do {
            hints = try await characterRoot.ruleSheetHints(pdfId: pdfId)
            name = characterRoot.pdfRoot.pdfName(of: pdfId)
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// The PDFs, to pick a character sheet from; goes back once one is picked.
struct CharacterRuleSheetList: View {
    let characterRoot: CharacterRootModel
    let onPick: (UUID) -> Void

    @State private var selection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        characterRoot.pdfRoot.viewController.linkListView(type: .selection, itemSelectionModel: selection)
            .navigationTitle(Text("Character Sheet", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .onChange(of: selection.itemId) {
                guard let itemId = selection.itemId else { return }
                onPick(itemId)
                dismiss()
            }
    }
}

/// How the entries of one list are written onto a Character.
struct CharacterRuleListPlanFields: View {
    @Binding var plan: CharacterRuleListPlan

    var body: some View {
        LabeledContent {
            TextField(text: $plan.group) {
                Text("Name of the group", bundle: .module)
            }
            .multilineTextAlignment(.trailing)
        } label: {
            Text("Group", bundle: .module)
        }
        Picker(selection: $plan.value) {
            Text("Rank", bundle: .module).tag(CharacterRuleListPlan.Value.rank)
            Text("Value plus bonus", bundle: .module).tag(CharacterRuleListPlan.Value.calculated)
            Text("Bonus only", bundle: .module).tag(CharacterRuleListPlan.Value.bonus)
        } label: {
            Text("Value of the entry", bundle: .module)
        }
        if plan.value == .calculated {
            ForEach($plan.bases) { $base in
                LabeledContent {
                    TextField(text: $base.name) {
                        Text("Name of the value", bundle: .module)
                    }
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                } label: {
                    CharacterRuleListBaseLabel(type: base.type)
                }
            }
            LabeledContent {
                TextField(text: $plan.die) {
                    Text(verbatim: "D20")
                }
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
            } label: {
                Text("Die", bundle: .module)
            }
        }
        if plan.value != .rank {
            LabeledContent {
                TextField(text: $plan.bonusLine) {
                    Text(verbatim: "ZB")
                }
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
            } label: {
                Text("Bonus line", bundle: .module)
            }
        }
        if plan.kind == .weapons || plan.kind == .armor {
            LabeledContent {
                TextField(text: $plan.priceLine) {
                    Text("Not bought", bundle: .module)
                }
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
            } label: {
                Text("Price line", bundle: .module)
            }
        }
    }
}

private struct CharacterRuleListBaseLabel: View {
    let type: String

    var body: some View {
        switch type {
        case CharacterRuleListPlan.Words.melee: Text("Melee", bundle: .module)
        case CharacterRuleListPlan.Words.ranged: Text("Ranged", bundle: .module)
        case "": Text("Rolled with", bundle: .module)
        default: Text(verbatim: type)
        }
    }
}

/// "Apply Character Sheet…" of a creation or level-up Rule, for the screens of the Rule module.
public struct CharacterRuleSheetApplyView: View {
    public init(characterRoot: CharacterRootModel, ruleId: UUID) {
        self.characterRoot = characterRoot
        self.ruleId = ruleId
    }

    private let characterRoot: CharacterRootModel
    private let ruleId: UUID

    @State private var model: CharacterRuleSheetApplyModel?

    public var body: some View {
        Group {
            if let model {
                CharacterRuleSheetApplyForm(characterRoot: characterRoot, model: model)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard model == nil else { return }
            model = CharacterRuleSheetApplyModel(ruleId: ruleId, characterRoot: characterRoot)
        }
    }
}

private struct CharacterRuleSheetApplyForm: View {
    let characterRoot: CharacterRootModel
    @Bindable var model: CharacterRuleSheetApplyModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                CharacterRuleSheetPickerSection(characterRoot: characterRoot, hints: $model.hints)
                ForEach($model.rows) { $row in
                    Section {
                        Toggle(isOn: $row.isOn) {
                            Text(verbatim: row.name)
                        }
                        if row.isOn {
                            CharacterRuleListPlanFields(plan: $row.plan)
                        }
                    } footer: {
                        if row.isOn, !row.isTaken {
                            Text("No step of these Rules chooses from such a list yet, so only the list changes. Add a choice step that takes from it.", bundle: .module)
                        }
                    }
                }
                Section {
                    if model.rows.isEmpty {
                        Text("There are no list Rules of talents, spells, weapons or armor yet. Make them with \"New Rules from Table…\".", bundle: .module)
                    }
                } footer: {
                    Text("The rules for new characters and level-up of this game then take from these lists, with their conditions, and write each entry into its group.", bundle: .module)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("Apply Character Sheet", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.apply()
                        dismiss()
                    } label: {
                        Text("Apply", bundle: .module)
                    }
                    .disabled(!model.canApply)
                }
            }
        }
    }
}

#endif
