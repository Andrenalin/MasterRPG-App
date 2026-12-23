// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import SwiftUI

/// Analyzes one photo with Apple Intelligence and hands the title, description and tags to
/// `onAnalysisCompleted`, on device only.
@available(anyAppleOS 27.0, *)
public struct PhotoSummaryAnalysisView: View {

    let image: CGImage
    let onAnalysisCompleted: (PhotoSummaryAnalysis) -> Void

    @State private var model = PhotoSummaryAnalysisModel()
    @State private var selectedLanguage = OutputLanguage.forCurrentLocale()
    /// Owned so dismissing the sheet cancels the model work instead of leaving it running.
    @State private var analysisTask: Task<Void, Never>?

    public init(image: CGImage, onAnalysisCompleted: @escaping (PhotoSummaryAnalysis) -> Void) {
        self.image = image
        self.onAnalysisCompleted = onAnalysisCompleted
    }

    public var body: some View {
        VStack {
            Image(image, scale: 1, label: Text("Photo to analyze", bundle: .module))
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 12))
                .frame(maxHeight: 280)

            if model.isAnalyzing {
                ProgressView {
                    Text("Analyzing photo with Apple Intelligence...", bundle: .module)
                        .font(.headline)
                }
                .padding()
            } else {
                OutputLanguagePickerView(selectedLanguage: $selectedLanguage, model: .onDevice)

                Button(action: analyze) {
                    Label {
                        Text("Analyze Photo", bundle: .module)
                    } icon: {
                        Image(systemName: NetworkModules.generator.icon)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }

            if let error = model.lastError {
                AnalysisErrorBanner(message: error) { model.clearError() }
            }
        }
        .padding()
        .onDisappear { analysisTask?.cancel() }
    }

    // MARK: - Actions

    private func analyze() {
        // `isAnalyzing` is only set once the task runs, so a second tap before that would start a
        // second analysis; the task handle is the guard. See CODE_AUDIT_26 §5.116.
        guard !model.isAnalyzing, analysisTask == nil else { return }
        analysisTask = Task {
            defer { analysisTask = nil }
            let analysis = await model.analyze(image: image, outputLanguage: selectedLanguage.englishName)
            guard !Task.isCancelled, let analysis else { return }
            onAnalysisCompleted(analysis)
        }
    }
}

#endif
