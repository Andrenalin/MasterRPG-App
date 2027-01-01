// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import SwiftUI

/// Hosts the extra ways to make a Rule: it adds them to the Rule list's "+" menu. "New Rule from PDF" shows the flow that
/// follows (`RulePdfImportFlowView`: choose the PDF, read it, review the result) as a full screen cover on iOS and as a
/// window on macOS and visionOS; "New Rules from Table" shows its selector and review in a sheet.
struct RuleFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdf"
    static let tablesChoiceId = "tables"

    let root: RuleRootModel
    let model: RulePdfImportModel

    @Environment(\.routeActions) private var routeActions
    @Environment(ScenesManager.self) private var scenesManager
    @State private var isChoosingTables = false

    func body(content: Content) -> some View {
        content
            .environment(\.newItemSourceAction, action)
            .focusedValue(\.newItemSourceAction, action)
            .onAppear { connectRoute() }
            .onChange(of: routeActions) { connectRoute() }
            .sizedSheet(isPresented: $isChoosingTables, idealSize: .panelSheet) {
                if let characterRoot = root.characterRoot {
                    CharacterRuleListImportSheet(characterRoot: characterRoot)
                }
            }
#if os(iOS)
            .fullScreenCover(
                isPresented: Binding(get: { model.isActive }, set: { if !$0 { model.close() } }),
                onDismiss: model.screenDidClose
            ) {
                RulePdfImportFlowView(root: root, model: model)
            }
#endif
    }

    /// The window of the flow cannot route, so the list does for it.
    private func connectRoute() {
        let routeActions = routeActions
        model.openRule = { routeActions.routePage(.rule, $0, nil) }
    }

    private var action: NewItemSourceAction {
        var choices = [
            NewItemSourceAction.Choice(
                id: Self.choiceId,
                title: LocalizedStringResource("New Rule from PDF…", bundle: .module),
                systemImage: "doc.text.magnifyingglass"
            )
        ]
        // The list Rules are read by the Character module.
        if root.characterRoot != nil {
            choices.append(NewItemSourceAction.Choice(
                id: Self.tablesChoiceId,
                title: LocalizedStringResource("New Rules from Table…", bundle: .module),
                systemImage: "tablecells.badge.ellipsis"
            ))
        }
        let isChoosingTables = $isChoosingTables
        return NewItemSourceAction(id: .object(ObjectIdentifier(root)), choices: choices) { [weak model, scenesManager] choice in
            guard choice != Self.tablesChoiceId else {
                isChoosingTables.wrappedValue = true
                return
            }
            guard let model else { return }
            model.begin()
#if !os(iOS)
            if model.isChoosing {
                scenesManager.openWindow(.rulePdfImport, selection: WindowItemSelection(itemId: model.flowId))
            }
#endif
        }
    }
}

extension View {
    /// Without the PDF and Table modules (previews) the list has no "New Rule from PDF".
    @ViewBuilder
    func ruleFromPdfPresentation(root: RuleRootModel) -> some View {
        if let model = root.pdfImport {
            modifier(RuleFromPdfPresentationModifier(root: root, model: model))
        } else {
            self
        }
    }
}

#endif
