// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import SwiftUI

/// Presents "New Adventure from Generator…": the questions and the outline in a sheet, then the new Adventure opens, or an
/// alert tells what went wrong.
struct AdventureGeneratorPresentationModifier: ViewModifier {
    let model: AdventureGeneratorModel
    let characterRoot: CharacterRootModel
    /// Called with the new Adventure instead of opening it in the list.
    var onFinished: ((UUID) -> Void)?

    @Environment(\.routeActions) private var routeActions

    func body(content: Content) -> some View {
        content
            .sizedSheet(isPresented: isActive, idealSize: .pickerSheet) {
                AdventureGeneratorView(model: model, characterRoot: characterRoot)
            }
            .onChange(of: openableAdventureId) { _, adventureId in
                guard let adventureId else { return }
                if let onFinished {
                    onFinished(adventureId)
                } else {
                    routeActions.routePage(.adventure, adventureId, nil)
                }
                model.dismissResult()
            }
    }

    private var isActive: Binding<Bool> {
        // The sheet stays up until the new Adventure is opened behind it, so the navigation does not race its dismissal.
        Binding(get: { model.isActive || finishedAdventureId != nil }, set: { if !$0 { model.cancelSheet() } })
    }

    private var finishedAdventureId: UUID? {
        guard case let .finished(adventureId) = model.phase else { return nil }
        return adventureId
    }

    /// The new Adventure once nothing is left to tell about it.
    private var openableAdventureId: UUID? {
        model.missingParts == nil ? finishedAdventureId : nil
    }
}

#endif
