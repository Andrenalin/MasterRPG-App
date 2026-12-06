// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import PdfRPG
import SwiftUI

/// Hosts "New Character from PDF" of the Character list: it adds the choice to the list's "+"
/// menu and presents what follows, like `GenerateFromPhotoPresentationModifier` does for photos.
///
/// 1. A sheet to choose the PDF item, then (in the same sheet) the optional reference Character.
/// 2. A progress sheet while the PDF is read; Cancel saves nothing.
/// 3. An alert that offers to go to the new Character, or tells what went wrong.
struct CharacterFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdf"

    let root: CharacterRootModel

    @Environment(\.routeActions) private var routeActions

    @State private var model: CharacterPdfImportModel
    @State private var pdfSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)
    @State private var referenceSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    init(root: CharacterRootModel) {
        self.root = root
        _model = State(initialValue: CharacterPdfImportModel(steps: root.pdfImportSteps))
    }

    func body(content: Content) -> some View {
        content
            .environment(\.newItemSourceAction, action)
            .focusedValue(\.newItemSourceAction, action)
            .sizedSheet(isPresented: isChoosing, idealSize: .pickerSheet, onDismiss: model.sheetDidDismiss) {
                // One sheet for both choices: a second sheet could not open in the transaction
                // that closes the first.
                switch model.step {
                case .reference:
                    CharacterPdfPickerView(
                        title: Text("Choose a Reference Character", bundle: .module),
                        skipTitle: Text("Without Reference Character", bundle: .module),
                        onSkip: { model.chooseReference(nil) },
                        onCancel: model.cancelChoosing
                    ) {
                        root.viewController.linkListView(type: .selection, itemSelectionModel: referenceSelection)
                    }
                default:
                    CharacterPdfPickerView(title: Text("Choose a PDF", bundle: .module), onCancel: model.cancelChoosing) {
                        root.pdfRoot.viewController.linkListView(type: .selection, itemSelectionModel: pdfSelection)
                    }
                }
            }
            .onChange(of: pdfSelection.itemId) {
                guard let itemId = pdfSelection.itemId else { return }
                pdfSelection.resetSelection(itemId: nil, entryId: nil)
                model.choosePdf(itemId)
            }
            .onChange(of: referenceSelection.itemId) {
                guard let itemId = referenceSelection.itemId else { return }
                referenceSelection.resetSelection(itemId: nil, entryId: nil)
                model.chooseReference(itemId)
            }
            .sizedSheet(isPresented: isRunning, idealSize: .panelSheet) {
                CharacterPdfImportProgressView(model: model)
            }
            .alert(
                Text("Character Created", bundle: .module),
                isPresented: isFinished,
                presenting: finished
            ) { finished in
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
                Button {
                    routeActions.routePage(.value, finished.characterId, nil)
                } label: {
                    Text("Go to Character", bundle: .module)
                }
            } message: { finished in
                Text("The character \(finished.name) was created from the PDF. Go to the character?", bundle: .module)
            }
            .alert(
                Text("The PDF could not be read", bundle: .module),
                isPresented: isFailed,
                presenting: failureMessage
            ) { _ in
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: { message in
                Text(message)
            }
    }

    // MARK: - Action

    private var action: NewItemSourceAction {
        NewItemSourceAction(
            id: .object(ObjectIdentifier(root)),
            choices: [
                NewItemSourceAction.Choice(
                    id: Self.choiceId,
                    title: LocalizedStringResource("New Character from PDF…", bundle: .module),
                    systemImage: "doc.text.magnifyingglass"
                )
            ]
        ) { [weak model] _ in
            model?.begin()
        }
    }

    // MARK: - Bindings

    private var isChoosing: Binding<Bool> {
        Binding(get: { model.step != nil }, set: { if !$0, model.step != nil { model.cancelChoosing() } })
    }

    private var isRunning: Binding<Bool> {
        Binding(get: { model.isRunning }, set: { if !$0 { model.cancel() } })
    }

    private var finished: (characterId: UUID, name: String)? {
        guard case let .finished(characterId, name) = model.phase else { return nil }
        return (characterId, name)
    }

    private var isFinished: Binding<Bool> {
        Binding(get: { finished != nil }, set: { if !$0 { model.dismissResult() } })
    }

    private var failureMessage: String? {
        guard case let .failed(message) = model.phase else { return nil }
        return message
    }

    private var isFailed: Binding<Bool> {
        Binding(get: { failureMessage != nil }, set: { if !$0 { model.dismissResult() } })
    }
}

/// The list a PDF is chosen from, like the picker of "Clone Character".
private struct CharacterPdfPickerView<List: View>: View {
    let title: Text
    /// A button that goes on without choosing (the reference Character is optional).
    var skipTitle: Text?
    var onSkip: () -> Void = {}
    let onCancel: () -> Void
    @ViewBuilder let list: () -> List

    var body: some View {
        ManagedNavigationStack(name: "CharacterPdfPicker") {
            list()
                .navigationTitle(title)
                .navigationBarTitleDisplayModeAll(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) {
                            onCancel()
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .accessibilityLabel(Text("Cancel", bundle: .module))
                    }
                    if let skipTitle {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                onSkip()
                            } label: {
                                skipTitle
                            }
                        }
                    }
                }
        }
    }
}

extension View {
    func characterFromPdfPresentation(root: CharacterRootModel) -> some View {
        modifier(CharacterFromPdfPresentationModifier(root: root))
    }
}

#endif
