// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI
import PDFKit

struct SummaryAnalysisView: View {
    let itemId: UUID

    @Environment(PdfRootModel.self) private var root
    @Environment(\.navigator) private var navigator

    @State private var propertySelection = PdfPropertySelection()
    @State private var viewState: ViewState = .loading
    /// Kept for the page labels of the applied sections; the view state drops the document once the summary exists.
    @State private var loadedDocument: PDFDocument?

    var body: some View {
        ContentView(viewState: $viewState, propertySelection: $propertySelection)
            .navigationTitle(Text("PDF Analysis", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        navigator.back()
                    } label: {
                        Label {
                            Text("Cancel", bundle: .module)
                        } icon: {
                            Image(systemName: "xmark")
                        }
                    }
                    .accessibilityLabel(Text("Cancel PDF analysis", bundle: .module))
                    .accessibilityHint(Text("Closes the analysis view without applying changes", bundle: .module))
                }

                if case .extracted = viewState {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm) {
                            applyAndClose()
                        } label: {
                            Label {
                                Text("Apply", bundle: .module)
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                        }
                        .disabled(!propertySelection.hasAnySelected)
                        .accessibilityLabel(Text("Apply selected properties", bundle: .module))
                        .accessibilityHint(Text("Applies the selected properties to the PDF and closes", bundle: .module))
                    }
                }
            }
            .task {
                await loadPDF()
            }
            .moduleTint(root.config.module)
    }

    // MARK: - Actions

    private func loadPDF() async {
        // The task runs again on every appearance: a result, or a run that is on, stays.
        guard case .loading = viewState else { return }
        let document = await root.itemController.pdfDocument(for: itemId)
        guard !Task.isCancelled else { return }
        guard let document else {
            viewState = .unavailable
            return
        }
        loadedDocument = document
        viewState = .extracting(document)
    }

    private func applyAndClose() {
        guard case .extracted(let content) = viewState, propertySelection.hasAnySelected else {
            navigator.back()
            return
        }

        let document = loadedDocument
        // Pages outside the document are left out. See CODE_AUDIT_30 §5.35.
        let pageCount = document?.pageCount
        root.editController.applyExtractedContent(content, to: itemId, selection: propertySelection, forceSave: true, pageCount: pageCount) { position in
            pageCount.flatMap { PdfPageNumber.pageIndex(for: position, pageCount: $0) }.flatMap { document?.page(at: $0)?.label }
        }
        navigator.back()
    }

    // MARK: - ViewState

    fileprivate enum ViewState {
        case loading
        case extracting(PDFDocument)
        case extracted(PdfSummaryAnalysis)
        case unavailable
    }
}

private struct ContentView: View {
    @Binding var viewState: SummaryAnalysisView.ViewState
    @Binding var propertySelection: PdfPropertySelection

    var body: some View {
        switch viewState {
        case .loading:
            PdfLoadingView()
        case .extracting(let document):
            PdfSummaryAnalysisView(pdfDocument: document) { content in
                viewState = .extracted(content)
            }
        case .extracted(let content):
            SummaryPdfUpdateView(
                content: content,
                selectedProperties: $propertySelection
            )
        case .unavailable:
            PdfUnavailableView()
        }
    }
}

#endif

#if !os(tvOS)
    #Preview(traits: .mockData) {
        SummaryAnalysisView(itemId: PdfModel.previewId)
    }
#endif
