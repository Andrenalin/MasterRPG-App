// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The steps of a creation or level-up Rule: each with its kind and values, changed in an editor of its own.
struct CharacterRuleStepEditorView: View {
    let model: CharacterRuleStepEditorModel

    @Environment(\.dismiss) private var dismiss
    @State private var openedId: UUID?

    var body: some View {
        ManagedNavigationStack(name: "CharacterRuleStepEditor") {
            List {
                Section {
                    ForEach(model.rows) { row in
                        NavigationLink {
                            CharacterRuleStepDetailView(model: model, stepId: row.id)
                        } label: {
                            CharacterRuleStepRowView(row: row)
                        }
                        .contextMenu {
                            Button {
                                model.move(row.id, by: -1)
                            } label: {
                                Label {
                                    Text("Move Up", bundle: .module)
                                } icon: {
                                    Image(systemName: "arrow.up")
                                }
                            }
                            Button {
                                model.move(row.id, by: 1)
                            } label: {
                                Label {
                                    Text("Move Down", bundle: .module)
                                } icon: {
                                    Image(systemName: "arrow.down")
                                }
                            }
                        }
                    }
                    .onMove { model.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { model.remove(atOffsets: $0) }
                } footer: {
                    if !model.isList {
                        Text("Creating a character and raising a level run these steps from top to bottom. A step under another one runs for each entry that one chooses or takes.", bundle: .module)
                    }
                }
                Section {
                    Button {
                        openedId = model.add()
                    } label: {
                        Label {
                            Text("Add Step", bundle: .module)
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .navigationTitle(Text(verbatim: model.ruleName))
            .navigationBarTitleDisplayModeAll(.inline)
            .navigationDestination(item: $openedId) { stepId in
                CharacterRuleStepDetailView(model: model, stepId: stepId)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done", bundle: .module)
                    }
                }
            }
        }
    }
}

/// A step in the list: its kind, title and what it does.
struct CharacterRuleStepRowView: View {
    let row: CharacterRuleStepRow

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            if row.depth > 0 {
                ForEach(0..<row.depth, id: \.self) { _ in
                    Image(systemName: "arrow.turn.down.right")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            Image(systemName: row.step.step?.kind.systemImage ?? "doc.text")
                .foregroundStyle(row.step.step == nil ? .secondary : .primary)
                .accessibilityLabel(row.step.step.map { Text($0.kind.displayName) } ?? Text("Text", bundle: .module))
            VStack(alignment: .leading) {
                if row.step.title.isEmpty {
                    Text("Untitled Step", bundle: .module)
                } else {
                    Text(verbatim: row.step.title)
                }
                if let step = row.step.step {
                    Text(verbatim: step.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if !row.step.text.isEmpty {
                    Text(LinkBuilder.labels(in: row.step.text).markDown())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }
}

#endif
