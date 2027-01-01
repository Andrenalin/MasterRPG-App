// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import PdfRPG
import SwiftUI

/// The sheet shown while the sheet PDF is read: the page with a scanner over it, and beside it (compact width: below it) what
/// is being done, what was read and Cancel.
struct CharacterPdfImportProgressView: View {
    let model: CharacterPdfImportModel

    var body: some View {
        PdfImportExtractionLayout(snapshot: model.scanSnapshot, page: model.scanPage, areas: [], isScanning: model.isRunning) {
            CharacterPdfImportInfoView(model: model)
        }
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
    }
}

/// The right (or lower) half: header, bar, what was read or the question about a table, and Cancel.
private struct CharacterPdfImportInfoView: View {
    let model: CharacterPdfImportModel

    var body: some View {
        VStack(alignment: .leading) {
            PdfImportHeaderView(
                systemImage: "doc.richtext",
                tint: .accentColor,
                title: Text(verbatim: model.pdfName),
                subtitle: Text("New Character from PDF", bundle: .module)
            )
            if let choice = model.tableChoice {
                CharacterTableChoiceView(choice: choice, answer: model.answerTable)
            } else {
                ProgressView {
                    Text(model.stepTitle)
                        .contentTransition(.interpolate)
                }
                .frame(maxWidth: .infinity)
                .animation(.smooth, value: model.stepTitle)
                CharacterPdfReadValuesView(pairs: model.readPairs)
            }
            Button(role: .cancel) {
                model.cancel()
            } label: {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)
            .disabled(model.isFinishing)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// What was read from the sheet, in its order.
private struct CharacterPdfReadValuesView: View {
    let pairs: [CharacterSheetPair]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading) {
                ForEach(pairs.indices, id: \.self) { index in
                    LabeledContent {
                        Text(verbatim: pairs[index].value)
                            .multilineTextAlignment(.trailing)
                    } label: {
                        Text(verbatim: pairs[index].label)
                    }
                    .accessibilityElement(children: .combine)
                    Divider()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The question that comes up while the import runs: several tables of the library have the
/// entries of a group, and no tag, folder or reference Character tells which one is meant.
private struct CharacterTableChoiceView: View {
    let choice: CharacterTableChoice
    let answer: (UUID?) -> Void

    var body: some View {
        List {
            Section {
                ForEach(choice.candidates) { candidate in
                    Button {
                        answer(candidate.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(candidate.name)
                                .font(.headline)
                            if !candidate.hints.isEmpty {
                                Text(candidate.hints.joined(separator: ", "))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Text("Matching entries: \(candidate.matchCount)", bundle: .module)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button(role: .destructive) {
                    answer(nil)
                } label: {
                    Text("Don't Link", bundle: .module)
                }
            } header: {
                Text("Which table holds “\(choice.groupTitle)”?", bundle: .module)
            } footer: {
                Text("Several tables have these entries. Choose the one to link.", bundle: .module)
            }
        }
    }
}

#Preview {
    CharacterPdfImportProgressView(
        model: CharacterPdfImportModel(
            steps: CharacterPdfImportSteps(
                source: { _, _ in PdfSourceContent(name: "Sheet", pairs: [], portraitImageData: nil) },
                read: { _, _, _ in CharacterImportResult(sections: [], pendingDice: []) },
                save: { _, _, _ in UUID() },
                name: { _ in "" }
            )
        )
    )
}

#endif
