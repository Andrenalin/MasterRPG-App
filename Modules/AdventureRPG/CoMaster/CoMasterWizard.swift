// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import SwiftUI

/// The wizard of a Co-Master game: the questions of the Adventure generator with the hours and the party instead of the places
/// and their size, then the outline to correct. When the Adventure is made, `onFinished` gets its id and the sheet closes.
struct CoMasterWizardModifier: ViewModifier {
    @Binding var isPresented: Bool
    let onFinished: (UUID) -> Void

    @State private var model: AdventureGeneratorModel
    private let characterRoot: CharacterRootModel

    init(isPresented: Binding<Bool>, root: AdventureRootModel, onFinished: @escaping (UUID) -> Void) {
        _isPresented = isPresented
        self.onFinished = onFinished
        characterRoot = root.characterRoot
        _model = State(initialValue: AdventureGeneratorModel(steps: root.generatorSteps))
    }

    func body(content: Content) -> some View {
        content
            .modifier(AdventureGeneratorPresentationModifier(model: model, characterRoot: characterRoot, onFinished: { id in
                isPresented = false
                onFinished(id)
            }))
            .onChange(of: isPresented) { _, shows in
                if shows {
                    model.begin(coMaster: CoMasterSettings())
                } else if model.phase == .asking {
                    model.cancelAsking()
                }
            }
            .onChange(of: model.isActive) { _, isActive in
                // Closed by "Cancel" or by the system: the caller's flag follows.
                if !isActive, isPresented, !model.isFinished { isPresented = false }
            }
    }
}

extension AdventureGeneratorModel {
    var isFinished: Bool {
        if case .finished = phase { true } else { false }
    }
}

public extension View {
    /// Presents the wizard of a Co-Master game while `isPresented` is set; `onFinished` gets the id of the new Adventure.
    func coMasterWizard(isPresented: Binding<Bool>, root: AdventureRootModel, onFinished: @escaping (UUID) -> Void) -> some View {
        modifier(CoMasterWizardModifier(isPresented: isPresented, root: root, onFinished: onFinished))
    }
}

#endif
