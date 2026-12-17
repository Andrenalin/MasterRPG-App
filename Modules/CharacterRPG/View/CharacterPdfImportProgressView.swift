// @copyright André Trettin

#if !os(tvOS)

import GeneratorRPG
import SwiftUI

/// The sheet shown while the sheet PDF is read: what is being done, and Cancel.
struct CharacterPdfImportProgressView: View {
    let model: CharacterPdfImportModel

    var body: some View {
        VStack {
            if let choice = model.tableChoice {
                CharacterTableChoiceView(choice: choice, answer: model.answerTable)
            } else {
                Spacer()
                ProgressView {
                    Text(model.stepTitle)
                }
                Spacer()
            }
            Button(role: .cancel) {
                model.cancel()
            } label: {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.bordered)
        }
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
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

#endif
