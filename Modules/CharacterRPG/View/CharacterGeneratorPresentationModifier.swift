// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Presents "New Character from Rule" as a sheet, and goes to the Character once it is made.
struct CharacterGeneratorPresentationModifier: ViewModifier {
    let model: CharacterGeneratorModel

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
                CharacterGeneratorView(model: model)
            }
    }
}

extension View {
    @ViewBuilder
    func characterGeneratorPresentation(model: CharacterGeneratorModel?) -> some View {
        if let model {
            modifier(CharacterGeneratorPresentationModifier(model: model))
        } else {
            self
        }
    }
}

#endif
