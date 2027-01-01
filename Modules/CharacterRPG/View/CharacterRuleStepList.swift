// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Leading indent of a sub-step's card per level.
private let subStepLeadingInset: CGFloat = 20

/// The steps of a Rule in the scrolling editor of its view, like the editors of Dice and Weather: every field of every
/// step is changed right there. A step is dragged by its handle to move it with its sub-steps. A Rule dropped on a step
/// is linked in its words.
public struct CharacterRuleStepList<LinkType: LinkDataTransferable, Linked: View>: View {
    /// - Parameters:
    ///   - title: the header of the section; `nil` for the steps of a Rule shown under a step.
    ///   - linked: what stands under a step, such as the Rules it links.
    public init(
        model: CharacterRuleStepEditorModel, title: String?, linkTypes: LinkType.Type,
        onSelect: @escaping @MainActor (UUID) -> Void = { _ in },
        @ViewBuilder linked: @escaping (CharacterCreationRule.Step) -> Linked
    ) {
        self.model = model
        self.title = title
        self.linkTypes = linkTypes
        self.onSelect = onSelect
        self.linked = linked
    }

    private let model: CharacterRuleStepEditorModel
    private let title: String?
    private let linkTypes: LinkType.Type
    private let onSelect: @MainActor (UUID) -> Void
    private let linked: (CharacterCreationRule.Step) -> Linked

    public var body: some View {
        if let title {
#if os(macOS)
            Divider()
                .padding(.top)
#endif
            Text(verbatim: title)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        ForEach(model.rows) { row in
            CharacterRuleStepCard(model: model, row: row, linkTypes: linkTypes, onSelect: onSelect)
            linked(row.step)
        }
        Button {
            onSelect(model.add())
        } label: {
            Label {
                Text("Add Step", bundle: .module)
            } icon: {
                Image(systemName: "plus")
            }
        }
        if !model.isList, model.hasSteps {
            Text("Creating a character and raising a level run these steps from top to bottom. A step under another one runs for each entry that one chooses or takes.", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One step with all its fields. What is typed is written a moment after the last change, or when the card goes away.
private struct CharacterRuleStepCard<LinkType: LinkDataTransferable>: View {
    init(
        model: CharacterRuleStepEditorModel, row: CharacterRuleStepRow, linkTypes: LinkType.Type,
        onSelect: @escaping @MainActor (UUID) -> Void
    ) {
        self.model = model
        self.row = row
        self.linkTypes = linkTypes
        self.onSelect = onSelect
        _draft = State(initialValue: row.step)
        _written = State(initialValue: row.step)
    }

    private let model: CharacterRuleStepEditorModel
    private let row: CharacterRuleStepRow
    private let linkTypes: LinkType.Type
    private let onSelect: @MainActor (UUID) -> Void

    @State private var draft: CharacterCreationRule.Step
    /// The step as it was last written or read, to tell typing from a change made elsewhere.
    @State private var written: CharacterCreationRule.Step
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading) {
            CharacterRuleStepCardHeader(model: model, stepId: row.id, title: $draft.title)
            TextField(text: $draft.text, axis: .vertical) {
                Text("Words of the step", bundle: .module)
            }
            Group(sections: CharacterRuleStepBodyFields(model: model, stepId: row.id, draft: $draft, commit: commit)) { sections in
                ForEach(sections) { section in
                    if !section.header.isEmpty {
                        Divider()
                        section.header
                            .font(.subheadline.bold())
                    }
                    section.content
                    section.footer
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if draft.step?.kind != .listEntry, draft.step?.kind != .write {
                Button {
                    commit()
                    onSelect(model.add(to: row.id))
                } label: {
                    Label {
                        Text("Add Sub-Step", bundle: .module)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding()
        .background(isTargeted ? Color.accentColor.opacity(0.2) : Color.clear, in: .rect(cornerRadius: 8))
        .background(.fill.quaternary, in: .rect(cornerRadius: 8))
        .padding(.leading, CGFloat(row.depth) * subStepLeadingInset)
        .simultaneousGesture(TapGesture().onEnded { onSelect(row.id) })
        .dropDestination(for: linkTypes) { items, _ in
            guard let item = items.first else { return false }
            commit()
            return model.drop(item, on: row.id)
        } isTargeted: {
            isTargeted = $0
        }
        .onChange(of: row.step, initial: true) {
            guard row.step != written else { return }
            draft = row.step
            written = row.step
        }
        .task(id: draft) {
            guard draft != written else { return }
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            commit()
        }
        .onDisappear(perform: commit)
    }

    private func commit() {
        guard draft != written else { return }
        written = draft
        model.update(draft)
    }
}

/// The handle a step is moved by, its title and the button that removes it with its sub-steps.
private struct CharacterRuleStepCardHeader: View {
    let model: CharacterRuleStepEditorModel
    let stepId: UUID
    @Binding var title: String

    var body: some View {
        HStack {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .minimumHitArea()
                .draggable(for: .rule, itemId: model.ruleId, entryId: stepId, name: title, isMove: true)
                .contextMenu {
                    Button {
                        model.move(stepId, by: -1)
                    } label: {
                        Label {
                            Text("Move Up", bundle: .module)
                        } icon: {
                            Image(systemName: "arrow.up")
                        }
                    }
                    Button {
                        model.move(stepId, by: 1)
                    } label: {
                        Label {
                            Text("Move Down", bundle: .module)
                        } icon: {
                            Image(systemName: "arrow.down")
                        }
                    }
                }
                .accessibilityLabel(Text("Move Step", bundle: .module))
                .accessibilityActions {
                    Button {
                        model.move(stepId, by: -1)
                    } label: {
                        Text("Move Up", bundle: .module)
                    }
                    Button {
                        model.move(stepId, by: 1)
                    } label: {
                        Text("Move Down", bundle: .module)
                    }
                }
            TextField(text: $title) {
                Text("Title", bundle: .module)
            }
            .font(.headline)
            Button(role: .destructive) {
                model.remove(stepId)
            } label: {
                Label {
                    Text("Delete Step", bundle: .module)
                } icon: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.white, .red)
                }
                .labelStyle(.iconOnly)
                .imageScale(.large)
                .minimumHitArea()
            }
            .buttonStyle(.borderless)
        }
    }
}

extension CharacterRootModel {
    /// The list Rules a choice can take from.
    @MainActor
    func listChoices() -> [CharacterRuleTableChoice] {
        (ruleProvider?.lists() ?? []).map { CharacterRuleTableChoice(id: $0.id, name: $0.name, module: .rule) }
    }
}

extension CharacterRuleStepEditorModel {
    /// The editor of the steps of a Rule of the library, with the Tables and lists the Character module knows.
    public convenience init(
        ruleId: UUID, characterRoot: CharacterRootModel?,
        rule: @escaping @MainActor (UUID) -> CharacterCreationRule?,
        save: @escaping @MainActor ([CharacterCreationRule.Step], UUID) -> Void
    ) {
        self.init(
            ruleId: ruleId, rule: rule,
            tables: characterRoot?.tableChoices() ?? [],
            lists: characterRoot?.listChoices() ?? [],
            save: save
        )
    }
}

#Preview {
    @Previewable @State var model = CharacterRuleStepEditorModel(
        ruleId: UUID(),
        rule: { id in
            CharacterCreationRule(id: id, name: "Creation", steps: [
                CharacterCreationRule.Step(
                    id: UUID(), title: "Choose a People", text: "",
                    step: RuleStep(kind: .choice, options: ["Human", "Elf"])
                )
            ])
        },
        tables: [], save: { _, _ in }
    )
    ScrollView {
        LazyVStack {
            CharacterRuleStepList(model: model, title: "Rule Sections", linkTypes: EmptyLinkTransferable.self) { _ in }
        }
        .padding()
    }
}

#endif
