// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The step editor of a Rule, for the screens of the Rule module.
public struct CharacterRuleStepsEditorSheet: View {
    public init(characterRoot: CharacterRootModel, ruleId: UUID, stepId: UUID? = nil) {
        self.characterRoot = characterRoot
        self.ruleId = ruleId
        self.stepId = stepId
    }

    private let characterRoot: CharacterRootModel
    private let ruleId: UUID
    private let stepId: UUID?
    /// Made once when the sheet appears: reading the Rule can change it, which a view's `init` must not do.
    @State private var model: CharacterRuleStepEditorModel?
    @State private var isLoaded = false

    public var body: some View {
        Group {
            if let model {
                CharacterRuleStepEditorView(model: model, openStepId: stepId)
            } else if isLoaded {
                ContentUnavailableView {
                    Label {
                        Text("The steps cannot be edited", bundle: .module)
                    } icon: {
                        Image(systemName: "list.bullet.clipboard")
                    }
                }
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard !isLoaded else { return }
            model = characterRoot.stepEditorModel(for: ruleId)
            isLoaded = true
        }
    }
}

extension CharacterRootModel {
    /// `nil` without the module that hands in the Rules.
    @MainActor
    func stepEditorModel(for ruleId: UUID) -> CharacterRuleStepEditorModel? {
        guard let ruleProvider else { return nil }
        return CharacterRuleStepEditorModel(
            ruleId: ruleId,
            rule: { ruleProvider.creationRule($0) },
            tables: tableChoices(),
            lists: listChoices(),
            save: { ruleProvider.saveSteps($0, ruleId: $1) }
        )
    }

    /// The list Rules a choice can take from.
    @MainActor
    func listChoices() -> [CharacterRuleTableChoice] {
        (ruleProvider?.lists() ?? []).map { CharacterRuleTableChoice(id: $0.id, name: $0.name, module: .rule) }
    }
}

#endif
