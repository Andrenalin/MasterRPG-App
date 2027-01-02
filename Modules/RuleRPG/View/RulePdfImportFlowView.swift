// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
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
                    RulePdfPrepareView(model: model, root: root)
                        .transition(.opacity)
                case .running:
                    RulePdfExtractionView(model: model)
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.92))))
                case .choosingLists:
                    if let choice = model.listChoice {
                        RulePdfListChoiceView(model: model, choice: choice, characterRoot: root.characterRoot)
                            .transition(.opacity)
                    }
                case .reviewing:
                    if let review = model.review {
                        RulePdfReviewView(model: review, root: root, notes: model.notes)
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
                Text("Everything made from the PDF is deleted: its Rules, Characters, portraits and Tables.", bundle: .module)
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
                subtitle: Text("Choose a rulebook. Its tables become Tables, its stat blocks Characters, and its rules for new characters and level-up Rules.", bundle: .module)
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
    let root: RuleRootModel

    @AppStorage(RulePdfImportModel.describesKey) private var describesItems = true

    var body: some View {
        // More than fits a small screen: it scrolls, and Start stays at the bottom.
        ScrollView {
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
                    OutputLanguagePickerView(selectedLanguage: $model.language, model: model.stepModel)
                }
                Text(
                    "Rules, descriptions and tags are written in this language. It was recognized from the text of the PDF; change it if it is wrong.",
                    bundle: .module
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                RulePdfModelChoiceView(model: model)
                VStack(alignment: .leading) {
                    PdfImportSelectionToggle(.ruleTables, title: Text("Make Tables", bundle: .module))
                    PdfImportSelectionToggle(.ruleCharacters, title: Text("Make Monsters & NPCs", bundle: .module))
                    Text("The Tables that the rules for new characters and level-up link to are made in any case.", bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Below the switch that shows it: the switch stays where it is when it is turned off.
                if let characterRoot = root.characterRoot {
                    RulePdfTemplateChoiceView(model: model, characterRoot: characterRoot)
                }
                VStack(alignment: .leading) {
                    Toggle(isOn: $describesItems) {
                        Text("Describe What Is Made", bundle: .module)
                    }
                    Text("A model writes a description and tags for each new item. It takes long for a big book.", bundle: .module)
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

/// The optional template Character of the monsters, and what happens without one. Gone while no monsters are made.
private struct RulePdfTemplateChoiceView: View {
    let model: RulePdfImportModel
    let characterRoot: CharacterRootModel

    @AppStorage(PdfImportSelection.ruleCharacters.rawValue) private var makesCharacters = true

    var body: some View {
        if makesCharacters {
            VStack {
                CharacterTemplateChoiceView(root: characterRoot, name: model.templateName) { model.chooseTemplate($0) }
                if model.templateId == nil {
                    CharacterSheetChoiceView(root: characterRoot, name: model.sheetName) { model.chooseSheet($0) }
                    Text("Without a template, the values of a monster are put into groups as in New Character from PDF, or into those of the character sheet you choose.", bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// The PDF is read: which of its Tables also become list Rules.
private struct RulePdfListChoiceView: View {
    let model: RulePdfImportModel
    let choice: CharacterRuleListImportChoice
    let characterRoot: CharacterRootModel?

    var body: some View {
        CharacterRuleListImportChoiceView(choice: choice, characterRoot: characterRoot)
            .safeAreaInset(edge: .bottom) {
                Button {
                    model.continueImport()
                } label: {
                    Text("Continue", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .scenePadding()
            }
    }
}

/// Which model writes the steps, and what the choice means. It is the user's choice: there is no silent switch.
private struct RulePdfModelChoiceView: View {
    @Bindable var model: RulePdfImportModel

    var body: some View {
        if model.availableModels.isEmpty {
            Text("No language model is available. The chapters are saved as they are written in the book.", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LabeledContent {
                Picker(selection: $model.stepModel) {
                    ForEach(model.availableModels) { writer in
                        Text(writer.title).tag(writer)
                    }
                } label: {
                    Text("Model", bundle: .module)
                }
                .labelsHidden()
                // In one line: in a scroll view a wrapped menu is drawn over the text below it.
                .fixedSize()
            } label: {
                Text("Model", bundle: .module)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Group {
                switch model.stepModel {
                case .onDevice:
                    Text("The on-device model is private and works offline, but it is small: steps can be rough or missing. Check them against the book.", bundle: .module)
                case .privateCloud:
                    Text("Private Cloud Compute writes better steps. The text of the chapters on characters and level-up is sent to it; Apple cannot see what is sent.", bundle: .module)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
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
