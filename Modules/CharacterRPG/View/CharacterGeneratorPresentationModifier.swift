// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Presents "New Character from Rule" as a sheet, and goes to the Character once it is made.
struct CharacterGeneratorPresentationModifier: ViewModifier {
    let model: CharacterGeneratorModel
    let root: CharacterRootModel

    @Environment(\.routeActions) private var routeActions

    func body(content: Content) -> some View {
        content
            .sizedSheet(
                isPresented: Binding(get: { model.isPresented }, set: { if !$0 { model.close() } }),
                idealSize: .panelSheet,
                onDismiss: {
                    if let id = model.createdId { routeActions.routePage(.value, id, nil) }
                }
            ) {
                CharacterGeneratorView(model: model, root: root)
            }
    }
}

/// Presents "Level Up" as a sheet and offers it in the context menu of the Characters.
struct CharacterLevelUpPresentationModifier: ViewModifier {
    let model: CharacterLevelUpModel

    func body(content: Content) -> some View {
        content
            .environment(\.levelUpAction, LevelUpAction(id: .object(ObjectIdentifier(model))) { [weak model] itemId in
                model?.begin(characterId: itemId)
            })
            .sizedSheet(
                isPresented: Binding(get: { model.isPresented }, set: { if !$0 { model.close() } }),
                idealSize: .panelSheet
            ) {
                CharacterLevelUpView(model: model)
            }
    }
}

extension View {
    @ViewBuilder
    func characterLevelUpPresentation(model: CharacterLevelUpModel?) -> some View {
        if let model {
            modifier(CharacterLevelUpPresentationModifier(model: model))
        } else {
            self
        }
    }

    @ViewBuilder
    func characterGeneratorPresentation(model: CharacterGeneratorModel?, root: CharacterRootModel) -> some View {
        if let model {
            modifier(CharacterGeneratorPresentationModifier(model: model, root: root))
        } else {
            self
        }
    }
}

#endif
