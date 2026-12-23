// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI
import PDFKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

#if !os(tvOS)
    #Preview(traits: .mockData) {
        ContentExtractionView(itemId: PdfModel.previewId)
    }
#endif

struct ContentExtractionView: View {
    let itemId: UUID

    @Environment(PdfRootModel.self) private var root
    @Environment(\.navigator) private var navigator

    @State private var viewState: ViewState = .loading

    var body: some View {
        ContentView(viewState: $viewState)
            .navigationTitle(Text("PDF Extractor", bundle: .module))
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
                    .accessibilityLabel(Text("Cancel PDF extraction", bundle: .module))
                    .accessibilityHint(Text("Closes the extraction view without applying changes", bundle: .module))
                }

                if case .extracted = viewState {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            copyToClipboard()
                        } label: {
                            Label {
                                Text("Copy", bundle: .module)
                            } icon: {
                                Image(systemName: "doc.on.clipboard")
                            }
                        }
                        .accessibilityLabel(Text("Copy blocks to clipboard", bundle: .module))
                        .accessibilityHint(Text("Copies the extracted content blocks as text to the clipboard", bundle: .module))
                    }
                }
            }
            .task {
                await loadPDF()
            }
    }

    // MARK: - Actions

    private func loadPDF() async {
        // The task runs again on every appearance: a result, or a run that is on, stays.
        guard case .loading = viewState else { return }
        let document = await root.itemController.pdfDocument(for: itemId)
        guard !Task.isCancelled else { return }
        viewState = document.map(ViewState.extracting) ?? .unavailable
    }

    private func copyToClipboard() {
        guard case .extracted(let content, _) = viewState else {
            return
        }

        var text = ""
        for block in content {
            text += block.title + "\n"
            text += block.content + "\n"
            text += "\n"
        }

        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }

    // MARK: - ViewState

    fileprivate enum ViewState {
        case loading
        case extracting(PDFDocument)
        case extracted([BlockEntryGenModel], pageCount: Int)
        case unavailable
    }
}

private struct ContentView: View {
    @Binding var viewState: ContentExtractionView.ViewState

    var body: some View {
        switch viewState {
        case .loading:
            PdfLoadingView()
        case .extracting(let document):
            PdfContentExtractionView(pdfDocument: document) { content in
                viewState = .extracted(content, pageCount: document.pageCount)
            }
        case .extracted(let content, let pageCount):
            ContentBlocksView(content: content, pageCount: pageCount)
        case .unavailable:
            PdfUnavailableView()
        }
    }
}

#endif
