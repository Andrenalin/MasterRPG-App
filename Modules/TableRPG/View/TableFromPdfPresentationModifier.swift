// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import PdfRPG
import SwiftUI

/// Hosts "New Table from PDF" of the Table list: it adds the choice to the list's "+" menu and
/// presents what follows, like `AdventureFromPdfPresentationModifier` does.
///
/// 1. A sheet to choose the PDF item.
/// 2. A progress sheet while the PDF is read; a Cancel before the save saves nothing (see `PdfImportRun`).
/// 3. An alert that offers to go to the new tables, or tells what went wrong.
struct TableFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdf"

    let root: TableRootModel

    @Environment(\.routeActions) private var routeActions

    @State private var model: TablePdfImportModel
    @State private var pdfSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    init(root: TableRootModel) {
        self.root = root
        _model = State(initialValue: TablePdfImportModel(steps: root.pdfImportSteps))
    }

    func body(content: Content) -> some View {
        content
            .environment(\.newItemSourceAction, action)
            .focusedValue(\.newItemSourceAction, action)
            .sizedSheet(isPresented: isChoosing, idealSize: .pickerSheet, onDismiss: model.sheetDidDismiss) {
                PdfImportPickerSheet(
                    name: "TablePdfPicker", title: Text("Choose a PDF", bundle: .module), onCancel: model.cancelChoosing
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
                TablePdfImportProgressView(model: model)
            }
            .alert(
                // All that was found may be in the library already: then nothing was created.
                finished?.tableCount == 0
                    ? Text("Already in Your Library", bundle: .module) : Text("Tables Created", bundle: .module),
                isPresented: isFinished,
                presenting: finished
            ) { finished in
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
                Button {
                    routeActions.routePage(.table, finished.firstTableId, nil)
                } label: {
                    Text(finished.tables.count == 1 ? "Go to Table" : "Go to Tables", bundle: .module)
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
    private static func message(for finished: TablePdfImportOutcome) -> String {
        let made: String = if finished.tableCount == 0 {
            String(localized: "No new tables were created.", bundle: .module)
        } else if finished.tableCount == 1, finished.folderId == nil, finished.hasWarnings {
            String(localized: "The table \(finished.folderName) was created from the PDF. It may be incomplete: its description tells what to check.", bundle: .module)
        } else if finished.tableCount == 1, finished.folderId == nil {
            String(localized: "The table \(finished.folderName) was created from the PDF.", bundle: .module)
        } else if finished.hasWarnings {
            String(localized: "\(finished.tableCount) tables from the PDF were created in \(finished.folderName). Some may be incomplete: their description tells what to check.", bundle: .module)
        } else {
            String(localized: "\(finished.tableCount) tables from the PDF were created in \(finished.folderName).", bundle: .module)
        }
        return [made, PdfImportReuseText.summary(of: finished.tables.map(\.origin)), String(localized: "Go to the tables?", bundle: .module)]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Action

    private var action: NewItemSourceAction {
        NewItemSourceAction(
            id: .object(ObjectIdentifier(root)),
            choices: [
                NewItemSourceAction.Choice(
                    id: Self.choiceId,
                    title: LocalizedStringResource("New Table from PDF…", bundle: .module),
                    systemImage: "doc.text.magnifyingglass"
                )
            ]
        ) { [weak model] _ in
            model?.begin()
        }
    }

    // MARK: - Bindings

    private var isChoosing: Binding<Bool> {
        Binding(get: { model.isChoosing }, set: { if !$0, model.isChoosing { model.cancelChoosing() } })
    }

    private var isRunning: Binding<Bool> {
        Binding(get: { model.isRunning }, set: { if !$0 { model.cancel() } })
    }

    private var finished: TablePdfImportOutcome? {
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

/// The sheet shown while the PDF is read: how far it is, and Cancel.
private struct TablePdfImportProgressView: View {
    let model: TablePdfImportModel

    var body: some View {
        PdfImportProgressSheet(
            title: model.isDescribing ? Text("Describing the tables", bundle: .module) : Text("Looking for tables", bundle: .module),
            fraction: model.fractionCompleted,
            detail: model.detail,
            isFinishing: model.isFinishing,
            onCancel: model.cancel
        )
    }
}

extension View {
    func tableFromPdfPresentation(root: TableRootModel) -> some View {
        modifier(TableFromPdfPresentationModifier(root: root))
    }
}

#endif
