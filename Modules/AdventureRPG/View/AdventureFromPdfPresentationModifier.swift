// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import MapRPG
import SwiftUI

/// Hosts "New Adventure from PDF" of the Adventure list: it adds the choice to the list's "+" menu and shows the flow that
/// follows (`AdventurePdfImportFlowView`: choose the PDF, read it, review the result) as a full screen cover on iOS and as a
/// window on macOS and visionOS. There is no reference Adventure.
struct AdventureFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdf"

    let root: AdventureRootModel

    @Environment(\.routeActions) private var routeActions
    @Environment(ScenesManager.self) private var scenesManager
    /// "New Adventure from Generator…" shares the "+" menu with the PDF choice: a view has one new-item action.
    @State private var generator: AdventureGeneratorModel
    @State private var world: MapWorldWizard

    private static let worldChoiceId = "world"

    init(root: AdventureRootModel) {
        self.root = root
        _generator = State(initialValue: AdventureGeneratorModel(steps: root.generatorSteps))
        _world = State(initialValue: MapWorldWizard(root: root.mapRoot) { [weak root] mapId, mapFolderId in
            await root?.createWorldAdventure(ofMap: mapId, mapFolderId: mapFolderId)
        })
    }

    func body(content: Content) -> some View {
        let model = root.pdfImport
        content
            .modifier(AdventureGeneratorPresentationModifier(model: generator))
            .mapWorldWizard(world) { routeActions.routePage(.adventure, $0, nil) }
            .environment(\.newItemSourceAction, action(for: model))
            .focusedValue(\.newItemSourceAction, action(for: model))
            .onAppear { connectRoute(of: model) }
            .onChange(of: routeActions) { connectRoute(of: model) }
#if os(iOS)
            .fullScreenCover(
                isPresented: Binding(get: { model.isActive }, set: { if !$0 { model.close() } }),
                onDismiss: model.screenDidClose
            ) {
                AdventurePdfImportFlowView(root: root, model: model)
            }
#endif
    }

    /// The window of the flow cannot route, so the list does for it.
    private func connectRoute(of model: AdventurePdfImportModel) {
        let routeActions = routeActions
        model.openAdventure = { routeActions.routePage(.adventure, $0, nil) }
    }

    private func action(for model: AdventurePdfImportModel) -> NewItemSourceAction {
        NewItemSourceAction(
            id: .object(ObjectIdentifier(root)),
            choices: [
                NewItemSourceAction.Choice(
                    id: Self.choiceId,
                    title: LocalizedStringResource("New Adventure from PDF…", bundle: .module),
                    systemImage: "doc.text.magnifyingglass"
                ),
                NewItemSourceAction.Choice(
                    id: AdventureGeneratorModel.choiceId,
                    title: LocalizedStringResource("New Adventure from Generator…", bundle: .module),
                    systemImage: "wand.and.stars"
                ),
                NewItemSourceAction.Choice(
                    id: Self.worldChoiceId,
                    title: LocalizedStringResource("New World from Generator…", bundle: .module),
                    systemImage: "globe.europe.africa"
                )
            ]
        ) { [weak model, weak generator, weak world, scenesManager] choiceId in
            if choiceId == Self.worldChoiceId {
                world?.begin()
                return
            }
            if choiceId == AdventureGeneratorModel.choiceId {
                generator?.begin()
                return
            }
            guard let model else { return }
            model.begin()
#if !os(iOS)
            if model.isChoosing {
                scenesManager.openWindow(.adventurePdfImport, selection: WindowItemSelection(itemId: model.flowId))
            }
#endif
        }
    }
}

extension View {
    func adventureFromPdfPresentation(root: AdventureRootModel) -> some View {
        modifier(AdventureFromPdfPresentationModifier(root: root))
    }
}

#endif
