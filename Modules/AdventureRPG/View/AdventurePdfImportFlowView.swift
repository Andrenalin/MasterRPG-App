// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import PdfRPG
import SwiftUI

/// "New Adventure from PDF" as one screen with three parts that follow one another: the PDF is chosen, the PDF is read and
/// saved while the screen shows what is going on, the result is reviewed. It is a full screen cover on iOS and the content of
/// a window on macOS and visionOS (`AdventurePdfImportWindowContent`). The review cannot be left out: the run goes on to it.
struct AdventurePdfImportFlowView: View {
    let root: AdventureRootModel
    let model: AdventurePdfImportModel

    @State private var pdfSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    var body: some View {
        @Bindable var model = model
        ManagedNavigationStack(name: "AdventurePdfImport") {
            ZStack {
                switch model.phase {
                case .idle:
                    Color.clear
                case .choosing:
                    AdventurePdfChooseView(root: root, selection: pdfSelection)
                        .transition(.opacity)
                case .preparing:
                    AdventurePdfPrepareView(model: model, root: root)
                        .transition(.opacity)
                case .running:
                    AdventurePdfExtractionView(model: model)
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.92))))
                case .reviewing(_, _, let hasWarnings):
                    if let review = model.review {
                        AdventurePdfReviewView(model: review, root: root, hasWarnings: hasWarnings)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    } else {
                        PdfImportNothingToReviewView(title: Text("Nothing to Review", bundle: .module))
                    }
                case .failed(let message):
                    PdfImportFailedView(
                        title: Text("The PDF could not be read", bundle: .module), message: message,
                        dismissTitle: Text("OK", bundle: .module)
                    ) { model.close() }
                        .transition(.opacity)
                }
            }
            .animation(.smooth, value: model.phase)
            .navigationTitle(model.pdfTitle.isEmpty ? Text("Choose a PDF", bundle: .module) : Text(verbatim: model.pdfTitle))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                AdventurePdfImportToolbar(model: model)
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
                Text("The Adventure and everything made from the PDF are deleted: its Photos, Maps, Characters and Tables.", bundle: .module)
            }
        }
        // A pushed screen takes its environment from outside the stack: the screen of one item of the review needs these.
        .environment(model.review)
        .environment(root)
    }
}

/// Cancel (also with Escape) and, in the review, Done. Cancel in the review asks before it deletes what the import made; Done
/// deletes the items marked as removed.
struct AdventurePdfImportToolbar: ToolbarContent {
    let model: AdventurePdfImportModel

    var body: some ToolbarContent {
        if model.canCancel {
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
struct AdventurePdfChooseView: View {
    let root: AdventureRootModel
    let selection: ItemSelectionModel

    var body: some View {
        VStack {
            PdfImportHeaderView(
                systemImage: "doc.text.magnifyingglass",
                tint: .accentColor,
                title: Text("New Adventure from PDF", bundle: .module),
                subtitle: Text("Choose the PDF to read. Its pictures, maps, characters, tables and text become items.", bundle: .module)
            )
            root.pdfRoot.viewController.linkListView(type: .selection, itemSelectionModel: selection)
                .clipShape(.rect(cornerRadius: 12))
        }
        .scenePadding()
    }
}

/// The PDF is chosen: the language of the items is asked for (the language of the PDF is offered) before it is read.
struct AdventurePdfPrepareView: View {
    @Bindable var model: AdventurePdfImportModel
    let root: AdventureRootModel

    var body: some View {
        // More than fits a small screen: it scrolls, and Start stays at the bottom.
        ScrollView {
            VStack {
                PdfImportHeaderView(
                    systemImage: "doc.text.magnifyingglass",
                    tint: .accentColor,
                    title: Text(verbatim: model.pdfTitle),
                    subtitle: Text("New Adventure from PDF", bundle: .module)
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
                    OutputLanguagePickerView(selectedLanguage: $model.language, model: .onDevice)
                }
                Text(
                    "Names, descriptions and tags of what is found are written in this language. It was recognized from the text of the PDF; change it if it is wrong.",
                    bundle: .module
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                CharacterTemplateChoiceView(root: root.characterRoot, name: model.templateName) { model.chooseTemplate($0) }
                VStack(alignment: .leading) {
                    PdfImportSelectionToggle(.adventureMaps, title: Text("Make Maps", bundle: .module))
                    PdfImportSelectionToggle(.adventureCharacters, title: Text("Make Monsters & NPCs", bundle: .module))
                    PdfImportSelectionToggle(.adventureTables, title: Text("Make Tables", bundle: .module))
                    Text("What is switched off stays in the Adventure as text and pictures.", bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PdfImportReuseToggle()
            }
            .scenePadding()
        }
        .safeAreaInset(edge: .bottom) {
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
            .scenePadding()
        }
    }
}

/// The window of the flow on macOS and visionOS. It shows the flow that `root.pdfImport` runs, and closes when the flow ends.
public struct AdventurePdfImportWindowContent: View {
    public init(root: AdventureRootModel) {
        self.root = root
    }

    let root: AdventureRootModel

    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        let model = root.pdfImport
        Group {
            if model.isActive {
                AdventurePdfImportFlowView(root: root, model: model)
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

extension AdventurePdfImportModel {
    var isReviewing: Bool {
        if case .reviewing = phase { true } else { false }
    }

    /// Cancel is there in every part; in the review it discards the import.
    var canCancel: Bool {
        switch phase {
        case .choosing, .preparing, .running, .failed, .reviewing: true
        case .idle: false
        }
    }
}

#endif
