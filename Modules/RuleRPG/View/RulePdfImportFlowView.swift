// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import PdfRPG
import SwiftUI

/// "New Rule from PDF" as one screen with three parts that follow one another: the PDF is chosen, the PDF is read and saved
/// while the screen shows what is going on, the result is reviewed.
struct RulePdfImportFlowView: View {
    let root: RuleRootModel
    let model: RulePdfImportModel

    @State private var pdfSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    var body: some View {
        @Bindable var model = model
        ManagedNavigationStack(name: "RulePdfImport") {
            ZStack {
                switch model.phase {
                case .idle:
                    Color.clear
                case .choosing:
                    RulePdfChooseView(root: root, selection: pdfSelection)
                        .transition(.opacity)
                case .preparing:
                    RulePdfPrepareView(model: model)
                        .transition(.opacity)
                case .running:
                    RulePdfExtractionView(model: model)
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.92))))
                case .reviewing:
                    if let review = model.review {
                        RulePdfReviewView(model: review, root: root, notes: model.notes)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                case .failed(let message):
                    RulePdfFailedView(message: message) { model.close() }
                        .transition(.opacity)
                }
            }
            .animation(.smooth, value: model.phase)
            .navigationTitle(model.pdfTitle.isEmpty ? Text("Choose a PDF", bundle: .module) : Text(verbatim: model.pdfTitle))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                RulePdfImportToolbar(model: model)
            }
            .onChange(of: pdfSelection.itemId) {
                guard let itemId = pdfSelection.itemId else { return }
                pdfSelection.resetSelection(itemId: nil, entryId: nil)
                model.choosePdf(itemId)
            }
            .confirmationDialog(
                Text("Discard the Import?", bundle: .module), isPresented: $model.isConfirmingDiscard, titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    Task { await model.discardImport() }
                } label: {
                    Text("Discard", bundle: .module)
                }
            } message: {
                Text("The Rules and Tables made from the PDF are deleted.", bundle: .module)
            }
        }
        // A pushed screen takes its environment from outside the stack: the screen of one item of the review needs these.
        .environment(model.review)
        .environment(root)
    }
}

/// Cancel (also with Escape) and, in the review, Done. Cancel in the review asks before it deletes what the import made; Done
/// deletes the items marked as removed.
private struct RulePdfImportToolbar: ToolbarContent {
    let model: RulePdfImportModel

    var body: some ToolbarContent {
        if model.isActive {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    model.cancel()
                } label: {
                    Text("Cancel", bundle: .module)
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        if model.isReviewing {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await model.completeReview() }
                } label: {
                    Text("Done", bundle: .module)
                }
            }
        }
    }
}

/// The PDF is chosen from the list of PDFs, below a header.
private struct RulePdfChooseView: View {
    let root: RuleRootModel
    let selection: ItemSelectionModel

    var body: some View {
        VStack {
            PdfImportHeaderView(
                systemImage: "doc.text.magnifyingglass",
                tint: .accentColor,
                title: Text("New Rule from PDF", bundle: .module),
                subtitle: Text("Choose a rulebook. Its tables become Tables, and its rules for new characters and level-up become Rules.", bundle: .module)
            )
            if let pdfRoot = root.pdfRoot {
                pdfRoot.viewController.linkListView(type: .selection, itemSelectionModel: selection)
                    .clipShape(.rect(cornerRadius: 12))
            }
        }
        .scenePadding()
    }
}

/// The PDF is chosen: the language of the items is asked for (the language of the PDF is offered) before it is read.
private struct RulePdfPrepareView: View {
    @Bindable var model: RulePdfImportModel

    var body: some View {
        VStack {
            PdfImportHeaderView(
                systemImage: "doc.text.magnifyingglass",
                tint: .accentColor,
                title: Text(verbatim: model.pdfTitle),
                subtitle: Text("New Rule from PDF", bundle: .module)
            )
            if model.isDetectingLanguage {
                LabeledContent {
                    ProgressView()
                } label: {
                    Text("Output Language", bundle: .module)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                OutputLanguagePickerView(selectedLanguage: $model.language)
            }
            Text(
                "Rules, descriptions and tags are written in this language. It was recognized from the text of the PDF; change it if it is wrong.",
                bundle: .module
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            Label {
                if RulePdfStepWriter.isAvailable {
                    Text("Private Cloud Compute writes the steps. The text of the chapters on characters and level-up is sent to it.", bundle: .module)
                } else {
                    Text("Private Cloud Compute is not available. The chapters are saved as they are written in the book.", bundle: .module)
                }
            } icon: {
                Image(systemName: "cloud")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
            Button {
                model.start()
            } label: {
                Text("Start", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(model.isDetectingLanguage)
        }
        .scenePadding()
    }
}

private struct RulePdfFailedView: View {
    let message: String
    let onClose: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("The PDF could not be read", bundle: .module)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        } description: {
            Text(message)
        } actions: {
            Button {
                onClose()
            } label: {
                Text("OK", bundle: .module)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

/// The window of the flow on macOS and visionOS. It shows the flow that `root.pdfImport` runs, and closes when the flow ends.
public struct RulePdfImportWindowContent: View {
    public init(root: RuleRootModel) {
        self.root = root
    }

    let root: RuleRootModel

    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        if let model = root.pdfImport {
            Group {
                if model.isActive {
                    RulePdfImportFlowView(root: root, model: model)
                } else {
                    Color.clear
                }
            }
            .onAppear {
                if !model.isActive { dismiss() }
            }
            .onChange(of: model.isActive) { _, isActive in
                if !isActive { dismiss() }
            }
            .onDisappear { model.windowDidClose() }
        }
    }
}

#endif
