// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Presents "New Adventure from Generator…": the questions and the outline in a sheet, then the new Adventure opens, or an
/// alert tells what went wrong.
struct AdventureGeneratorPresentationModifier: ViewModifier {
    let model: AdventureGeneratorModel
    /// Called with the new Adventure instead of opening it in the list.
    var onFinished: ((UUID) -> Void)?

    @Environment(\.routeActions) private var routeActions

    func body(content: Content) -> some View {
        content
            .sizedSheet(isPresented: isActive, idealSize: .pickerSheet) {
                AdventureGeneratorView(model: model)
            }
            .onChange(of: finishedAdventureId) { _, adventureId in
                guard let adventureId else { return }
                if let onFinished {
                    onFinished(adventureId)
                } else {
                    routeActions.routePage(.adventure, adventureId, nil)
                }
                model.dismissResult()
            }
            .alert(
                Text(failureTitle, bundle: .module),
                isPresented: isFailed
            ) {
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: {
                Text(failureMessage, bundle: .module)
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

    private var isFailed: Binding<Bool> {
        Binding(get: { if case .failed = model.phase { true } else { false } }, set: { if !$0 { model.dismissFailure() } })
    }

    private var failureTitle: LocalizedStringKey {
        if case .failed(.build) = model.phase { "The adventure could not be created" } else { "No outline" }
    }

    private var failureMessage: LocalizedStringKey {
        if case .failed(.build) = model.phase {
            "A place could not be saved. Places that were saved before stay in your library."
        } else {
            "The model gave no usable outline. Try again, or choose the other model."
        }
    }
}

#endif
