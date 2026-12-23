// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Hosts "New Rule from PDF" of the Rule list: it adds the choice to the list's "+" menu and shows the flow that follows
/// (`RulePdfImportFlowView`: choose the PDF, read it, review the result) as a full screen cover on iOS and as a window on
/// macOS and visionOS.
struct RuleFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdf"

    let root: RuleRootModel
    let model: RulePdfImportModel

    @Environment(\.routeActions) private var routeActions
    @Environment(ScenesManager.self) private var scenesManager

    func body(content: Content) -> some View {
        content
            .environment(\.newItemSourceAction, action)
            .focusedValue(\.newItemSourceAction, action)
            .onAppear { connectRoute() }
            .onChange(of: routeActions) { connectRoute() }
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
        NewItemSourceAction(
            id: .object(ObjectIdentifier(root)),
            choices: [
                NewItemSourceAction.Choice(
                    id: Self.choiceId,
                    title: LocalizedStringResource("New Rule from PDF…", bundle: .module),
                    systemImage: "doc.text.magnifyingglass"
                )
            ]
        ) { [weak model, scenesManager] _ in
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
