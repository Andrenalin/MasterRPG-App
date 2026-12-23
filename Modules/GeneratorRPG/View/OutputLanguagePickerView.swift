// @copyright André Trettin

import SwiftUI

/// Language picker for on-device AI analysis flows.
///
/// Extracted from `PdfSummaryAnalysisView`, `TableSummaryAnalysisView`, and
/// `BatchTextSummaryExtractionView`, which each held a byte-for-byte identical private
/// `languagePicker` computed property — a plain `HStack` with `.labelsHidden()` and no
/// compensating accessibility label, so VoiceOver announced only the selected language, not
/// what it controls. `LabeledContent` ties the label and picker together the way
/// `ValuePickerEditor` already does elsewhere in the codebase. See CODE_AUDIT_9 §8.1/§8.3.
public struct OutputLanguagePickerView: View {
    @Binding var selectedLanguage: OutputLanguage
    /// The languages the model cannot write; marked in the list.
    @State private var unsupportedIds: Set<String> = []

    #if !os(tvOS)
    private let model: AdventureWriterModel?

    /// - Parameter model: the model that writes; its languages are checked. `nil` marks nothing.
    public init(selectedLanguage: Binding<OutputLanguage>, model: AdventureWriterModel? = nil) {
        _selectedLanguage = selectedLanguage
        self.model = model
    }
    #else
    public init(selectedLanguage: Binding<OutputLanguage>) {
        _selectedLanguage = selectedLanguage
    }
    #endif

    public var body: some View {
        LabeledContent {
            Picker(selection: $selectedLanguage) {
                ForEach(OutputLanguage.supported) { language in
                    OutputLanguageName(language: language, isSupported: !unsupportedIds.contains(language.id))
                        .tag(language)
                }
            } label: {
                Text("Output Language", bundle: .module)
            }
            .labelsHidden()
        } label: {
            Text("Output Language", bundle: .module)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        #if !os(tvOS)
        .task(id: model) {
            guard let model else {
                unsupportedIds = []
                return
            }
            var ids: Set<String> = []
            for language in OutputLanguage.supported {
                if await !model.supports(language) {
                    ids.insert(language.id)
                }
            }
            guard !Task.isCancelled else { return }
            unsupportedIds = ids
        }
        #endif
    }
}

private struct OutputLanguageName: View {
    let language: OutputLanguage
    let isSupported: Bool

    var body: some View {
        if isSupported {
            Text(verbatim: language.displayName)
        } else {
            Text("\(language.displayName) (not supported by the model)", bundle: .module)
        }
    }
}
