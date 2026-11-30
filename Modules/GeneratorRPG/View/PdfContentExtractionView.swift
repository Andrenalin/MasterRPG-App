// @copyright André Trettin

import CoreRPG
import SwiftUI
import PDFKit

public struct PdfContentExtractionView: View {

    @State private var model = PdfContentExtractionModel()
    /// Owned so dismissing the sheet cancels the on-device model work instead of leaving it
    /// running (and writing results) in the background. See CODE_AUDIT_18 §3.6.
    @State private var analysisTask: Task<Void, Never>?
    let pdfDocument: PDFDocument
    let onContentExtracted: ([BlockEntryGenModel]) -> Void
    
    public init(pdfDocument: PDFDocument, onContentExtracted: @escaping ([BlockEntryGenModel]) -> Void) {
        self.pdfDocument = pdfDocument
        self.onContentExtracted = onContentExtracted
    }

    public var body: some View {
        FoundationBasicView {
            VStack(spacing: 20) {
                if model.isExtracting {
                    ExtractingView(model: model)
                } else {
                    ExtractButtonView(action: analyze)
                }

                if let error = model.lastError {
                    AnalysisErrorBanner(message: error) { model.clearError() }
                }
            }
            .padding()
        }
        .onDisappear { analysisTask?.cancel() }
    }

    // MARK: - Subviews

    private func analyze() {
        // One extraction at a time: a fast second tap would start another before the first
        // one set `isExtracting`. See CODE_AUDIT_28 §5.22.
        guard !model.isExtracting, analysisTask == nil else { return }
        analysisTask = Task {
            defer { analysisTask = nil }
            let content = await model.extractForDelivery(from: pdfDocument)
            guard !Task.isCancelled, let content else { return }
            onContentExtracted(content)
        }
    }
}

private struct ExtractButtonView: View {
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            Label {
                Text("Extract PDF Text", bundle: .module)
            } icon: {
                Image(systemName: NetworkModules.generator.icon)
            }
        }
        .frame(maxWidth: .infinity)
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

private struct ExtractingView: View {
    let model: PdfContentExtractionModel

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)

            Text("Extracting PDF content with Apple Intelligence...", bundle: .module)
                .font(.headline)

            ProgressView(value: Double(model.resultModel.pageProgress.currentPage), total: Double(model.resultModel.pageProgress.totalPages)) {
                HStack {
                    Text("Page \(model.resultModel.pageProgress.currentPage)", bundle: .module)
                    Spacer()
                    Text("Total: \(model.resultModel.pageProgress.totalPages) pages", bundle: .module)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if !model.resultModel.extractionProgress.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .contentTransition(.symbolEffect(.automatic))
                        Text("Extracted \(model.resultModel.extractionProgress.count) blocks", bundle: .module)
                            .font(.subheadline)
                    }

                    // By position: two blocks with the same text had the same `stableId`.
                    // See CODE_AUDIT_31 §8.7.
                    ForEach(Array(model.resultModel.extractionProgress.prefix(3).enumerated()), id: \.offset) { _, block in
                        HStack {
                            Image(systemName: "doc.text.fill")
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: block.title)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                        }
                    }

                    if model.resultModel.extractionProgress.count > 3 {
                        Text("... and \(model.resultModel.extractionProgress.count - 3) more", bundle: .module)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color.secondary.opacity(0.1))
                .clipShape(.rect(cornerRadius: 8))
            }
        }
    }
}

#Preview {
    let document = PreviewAssetFixture.url(.pdf)
        .flatMap(PDFDocument.init(url:))
        ?? PDFDocument()
    PdfContentExtractionView(pdfDocument: document) { _ in }
}
