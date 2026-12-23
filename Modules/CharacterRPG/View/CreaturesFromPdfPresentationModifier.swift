// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import PdfRPG
import SwiftUI

/// Presents "New Monsters & NPCs from PDF" of the Character list, like `MapFromPdfPresentationModifier` does for maps. The
/// choice in the list's "+" menu is added by `CharacterFromPdfPresentationModifier`, which starts `model`.
///
/// 1. A sheet to choose the PDF item.
/// 2. A progress sheet while the PDF is read; a Cancel before the save saves nothing (see `PdfImportRun`).
/// 3. An alert that offers to go to the new Characters, or tells what went wrong.
struct CreaturesFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdfCreatures"

    let root: CharacterRootModel
    let model: CreaturePdfImportModel

    @Environment(\.routeActions) private var routeActions

    @State private var pdfSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    func body(content: Content) -> some View {
        content
            .sizedSheet(isPresented: isChoosing, idealSize: .pickerSheet, onDismiss: model.sheetDidDismiss) {
                PdfImportPickerSheet(
                    name: "CreaturePdfPicker", title: Text("Choose a PDF", bundle: .module), onCancel: model.cancelChoosing
                ) {
                    root.pdfRoot.viewController.linkListView(type: .selection, itemSelectionModel: pdfSelection)
                }
            }
            .onChange(of: pdfSelection.itemId) {
                guard let itemId = pdfSelection.itemId else { return }
                pdfSelection.resetSelection(itemId: nil, entryId: nil)
                model.choosePdf(itemId)
            }
            .sizedSheet(isPresented: isRunning, idealSize: .panelSheet) {
                CreaturePdfImportProgressView(model: model)
            }
            .alert(
                // All that was found may be in the library already: then nothing was created.
                finished?.creatures.contains(where: \.origin.isMade) == false
                    ? Text("Already in Your Library", bundle: .module) : Text("Monsters & NPCs Created", bundle: .module),
                isPresented: isFinished,
                presenting: finished
            ) { finished in
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
                Button {
                    routeActions.routePage(.value, finished.firstCharacterId, nil)
                } label: {
                    Text(finished.count == 1 ? "Go to Character" : "Go to Characters", bundle: .module)
                }
            } message: { finished in
                Text(verbatim: Self.message(for: finished))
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

    /// What the alert of a finished import says: what was made, and what the library had already.
    private static func message(for finished: CreaturePdfImportOutcome) -> String {
        let made = finished.creatures.filter(\.origin.isMade)
        let text: String = switch made.count {
        case 0: String(localized: "No new characters were created.", bundle: .module)
        case 1: String(localized: "The character \(made[0].name) was created from the PDF.", bundle: .module)
        default: String(localized: "\(made.count) characters from the PDF were created in \(finished.folderName).", bundle: .module)
        }
        let question = finished.count == 1
            ? String(localized: "Go to the character?", bundle: .module)
            : String(localized: "Go to the characters?", bundle: .module)
        return [text, PdfImportReuseText.summary(of: finished.creatures.map(\.origin)), question]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Bindings

    private var isChoosing: Binding<Bool> {
        Binding(get: { model.isChoosing }, set: { if !$0, model.isChoosing { model.cancelChoosing() } })
    }

    private var isRunning: Binding<Bool> {
        Binding(get: { model.isRunning }, set: { if !$0 { model.cancel() } })
    }

    private var finished: CreaturePdfImportOutcome? {
        guard case let .finished(outcome) = model.phase else { return nil }
        return outcome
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

/// The sheet shown while the PDF is read: what is being done, and Cancel.
private struct CreaturePdfImportProgressView: View {
    let model: CreaturePdfImportModel

    var body: some View {
        PdfImportProgressSheet(
            title: Text(model.stepTitle),
            fraction: model.fractionCompleted,
            detail: model.detail,
            isFinishing: model.isFinishing,
            onCancel: model.cancel
        )
    }
}

extension View {
    func creaturesFromPdfPresentation(root: CharacterRootModel, model: CreaturePdfImportModel) -> some View {
        modifier(CreaturesFromPdfPresentationModifier(root: root, model: model))
    }
}

#endif
