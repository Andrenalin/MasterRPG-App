// @copyright André Trettin

import CoreRPG
import SwiftUI

struct DetailEditorView: View {
    let root: RuleRootModel
    let model: RuleModel

    var body: some View {
#if os(tvOS)
        RuleSourceRow(model: model)
            .onChange(of: model.id, initial: true) {
                // A Rule of an older package or device still has its steps as lines.
                root.readStepLines(of: model.id)
                root.editController.editorModel.sheetRootModel?.reset(itemId: model.id)
            }
        if let sheetRootModel = root.editController.editorModel.sheetRootModel {
            SheetRootEditorView(
                root: root.rootController,
                sheetRootModel: sheetRootModel,
                headerTitle: String(localized: "Rule Sections", bundle: .ruleModule),
                linkTypes: LinkRuleModuleTransferable.self
            )
        }
#else
        RuleSectionsView(root: root, model: model)
        RuleSourceRow(model: model)
#endif
    }
}

#Preview(traits: .mockData) {
    DetailEditorView(root: .preview, model: .preview)
}
