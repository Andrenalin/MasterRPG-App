// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import PdfRPG
import SwiftUI

/// "New Character from Rule": the Rule, its choices with re-roll and lock, and the values of the Character they give.
/// Nothing is saved before "Create".
struct CharacterGeneratorView: View {
    let characterRoot: CharacterRootModel
    @Bindable var model: CharacterGeneratorModel

    var body: some View {
        ManagedNavigationStack(name: "CharacterGenerator") {
            Form {
                CharacterGeneratorRuleSection(model: model)
                if model.hasActions, let run = model.run {
                    if !model.levelUpRules.isEmpty {
                        CharacterGeneratorLevelSection(model: model)
                    }
                    if model.writerModel != nil {
                        CharacterGeneratorConceptSection(model: model)
                    }
                    CharacterGeneratorNameSection(model: model)
                    if model.takesSheet {
                        CharacterGeneratorSheetSection(characterRoot: characterRoot, model: model)
                    }
                    if run.hasPaidChoices {
                        CharacterRunPriceSection(model: model, run: run)
                            .disabled(model.isAdvising)
                    }
                    ForEach(run.activeSlots) { slot in
                        CharacterGeneratorSlotSection(model: model, run: run, slot: slot)
                            // What is changed while the model writes would be overwritten by it.
                            .disabled(model.isAdvising)
                    }
                    CharacterGeneratorValuesSection(model: model)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("New Character from Rule", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        model.close()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                    .disabled(model.isCreating)
                }
                if model.hasActions {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            model.rollAll()
                        } label: {
                            Label {
                                Text("Roll All", bundle: .module)
                            } icon: {
                                Image(systemName: "dice")
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            model.create()
                        } label: {
                            Text("Create", bundle: .module)
                        }
                        .disabled(model.isCreating || model.isReading || model.isReadingSheet || model.isAdvising)
                    }
                }
            }
            .alert(
                Text("That did not work", bundle: .module),
                isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }),
                presenting: model.failure
            ) { _ in
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: { message in
                Text(message)
            }
        }
        .interactiveDismissDisabled(model.isCreating)
        // The edited lines are run again when the editor closes.
        .sheet(item: Binding { model.stepEditor.map(CharacterRuleStepEditorSheet.init) } set: { if $0 == nil { model.stepEditor = nil } },
               onDismiss: model.load) { sheet in
            CharacterRuleStepEditorView(model: sheet.model)
        }
    }
}

/// The Rule that is followed, and reading it into its actions.
private struct CharacterGeneratorRuleSection: View {
    @Bindable var model: CharacterGeneratorModel

    private var selection: Binding<UUID?> {
        Binding { model.ruleId } set: { model.choose($0) }
    }

    var body: some View {
        Section {
            if model.rules.isEmpty {
                Text("There is no Rule on creating a character. \"New Rule from PDF\" makes one from a rulebook.", bundle: .module)
            } else {
                Picker(selection: selection) {
                    ForEach(model.rules) { rule in
                        Text(rule.name).tag(Optional(rule.id))
                    }
                } label: {
                    Text("Rule", bundle: .module)
                }
                if let ruleId = model.ruleId {
                    Button {
                        model.editSteps(of: ruleId)
                    } label: {
                        Label {
                            Text("Edit Steps…", bundle: .module)
                        } icon: {
                            Image(systemName: "list.bullet.clipboard")
                        }
                    }
                }
                if model.availableModels.isEmpty {
                    if !model.hasActions {
                        Text("No language model is available to read the Rule. You can set up its steps with \"Edit Steps…\".", bundle: .module)
                    }
                } else {
                    Picker(selection: $model.writerModel) {
                        Text("No AI", bundle: .module).tag(AdventureWriterModel?.none)
                        ForEach(model.availableModels) { writer in
                            Text(writer.title).tag(Optional(writer))
                        }
                    } label: {
                        Text("Model", bundle: .module)
                    }
                    if model.writerModel == nil {
                        if !model.hasActions {
                            Text("Pick a model to read the Rule, or set up its steps with \"Edit Steps…\".", bundle: .module)
                        }
                    } else if model.isReading {
                        LabeledContent {
                            ProgressView()
                        } label: {
                            Text("Reading the Rule", bundle: .module)
                        }
                    } else {
                        Button {
                            model.readRule()
                        } label: {
                            if model.hasActions {
                                Text("Read the Rule Again", bundle: .module)
                            } else {
                                Text("Read the Rule", bundle: .module)
                            }
                        }
                    }
                }
            }
        } footer: {
            if model.hasActions {
                Text("The Rule's steps are run as they are. Change them with \"Edit Steps…\"; reading the Rule again replaces them.", bundle: .module)
            } else if !model.rules.isEmpty {
                Text("The model reads the Rule once and writes what it does as steps into it. Check them; after that a character is made without a model.", bundle: .module)
            }
        }
    }
}

private struct CharacterRuleStepEditorSheet: Identifiable {
    let model: CharacterRuleStepEditorModel

    var id: ObjectIdentifier { ObjectIdentifier(model) }
}

private struct CharacterGeneratorLevelSection: View {
    @Bindable var model: CharacterGeneratorModel

    var body: some View {
        Section {
            Stepper(value: Binding { model.level } set: { model.setLevel($0) }, in: 1...CharacterRuleAction.largestLevel) {
                Text("Level \(model.level)", bundle: .module)
            }
            if model.level > 1 {
                Picker(selection: Binding { model.levelUpRuleId } set: { model.chooseLevelUp($0) }) {
                    ForEach(model.levelUpRules) { rule in
                        Text(rule.name).tag(Optional(rule.id))
                    }
                } label: {
                    Text("Level-Up Rule", bundle: .module)
                }
                if let ruleId = model.levelUpRuleId {
                    Button {
                        model.editSteps(of: ruleId)
                    } label: {
                        Label {
                            Text("Edit Level-Up Steps…", bundle: .module)
                        } icon: {
                            Image(systemName: "list.bullet.clipboard")
                        }
                    }
                    if !model.hasLevelUpSteps {
                        Text("The level-up Rule has no steps yet: only the level changes.", bundle: .module)
                            .foregroundStyle(.secondary)
                        if model.writerModel != nil {
                            if model.isReading {
                                LabeledContent {
                                    ProgressView()
                                } label: {
                                    Text("Reading the Rule", bundle: .module)
                                }
                            } else {
                                Button {
                                    model.readRule(ruleId, isLevelUp: true)
                                } label: {
                                    Text("Read the Level-Up Rule", bundle: .module)
                                }
                            }
                        }
                    }
                }
            }
        } header: {
            Text("Level", bundle: .module)
        }
    }
}

/// What kind of Character the model is to make.
private struct CharacterGeneratorConceptSection: View {
    @Bindable var model: CharacterGeneratorModel

    var body: some View {
        Section {
            TextField(text: $model.concept, axis: .vertical) {
                Text("A grumpy dwarf who guards a bridge", bundle: .module)
            }
            if model.isAdvising {
                LabeledContent {
                    ProgressView()
                } label: {
                    Text("Writing the Character", bundle: .module)
                }
            } else {
                Button {
                    model.fitToConcept()
                } label: {
                    Label {
                        Text("Fit to Concept", bundle: .module)
                    } icon: {
                        Image(systemName: "wand.and.stars")
                    }
                }
            }
            if let note = model.writingNote {
                Text(verbatim: note)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Concept", bundle: .module)
        } footer: {
            Text("With a concept the model chooses what fits it, else the dice decide. It spreads the points to suit and writes a name, a story and tags. Locked choices stay.", bundle: .module)
        }
    }
}

/// The name and the background story, which can be changed before "Create".
private struct CharacterGeneratorNameSection: View {
    @Bindable var model: CharacterGeneratorModel

    var body: some View {
        Section {
            TextField(text: $model.name, prompt: Text(model.suggestedName)) {
                Text("Name", bundle: .module)
            }
        } header: {
            Text("Name", bundle: .module)
        }
        Section {
            TextField(text: $model.story, axis: .vertical) {
                Text("Background Story", bundle: .module)
            }
        } header: {
            Text("Background Story", bundle: .module)
        }
    }
}

/// The character sheet the values are grouped like, for a Rule without a Blueprint.
private struct CharacterGeneratorSheetSection: View {
    let characterRoot: CharacterRootModel
    let model: CharacterGeneratorModel

    var body: some View {
        Section {
            NavigationLink {
                CharacterRuleSheetList(characterRoot: characterRoot) { pdfId in
                    model.chooseSheet(pdfId, named: characterRoot.pdfRoot.pdfName(of: pdfId))
                }
            } label: {
                LabeledContent {
                    if model.isReadingSheet {
                        ProgressView()
                    } else {
                        Text(verbatim: model.sheetName)
                    }
                } label: {
                    Text("Character Sheet", bundle: .module)
                }
            }
        } footer: {
            Text("The values are put into the groups of this character sheet. The Blueprint of the Rule keeps them.", bundle: .module)
        }
    }
}

/// Weapons, armor and the like that cost money are chosen without paying for them.
struct CharacterRunPriceSection: View {
    let model: any CharacterRunEditing
    let run: CharacterRuleRun

    var body: some View {
        Section {
            Toggle(isOn: Binding { run.ignoresPrices } set: { model.setIgnoresPrices($0) }) {
                Text("Ignore Prices", bundle: .module)
            }
        } footer: {
            Text("Weapons, armor and the like are chosen without paying for them.", bundle: .module)
        }
    }
}

/// One choice: what it is about, what it gave, re-roll, lock, and the options to change it. Each control is a row of the
/// form: stacked in one row, the steppers of a point spread overlap.
struct CharacterGeneratorSlotSection: View {
    let model: any CharacterRunEditing
    let run: CharacterRuleRun
    let slot: CharacterRuleRun.Slot

    var body: some View {
        let isLocked = run.locked.contains(slot.id)
        let action = run.action(of: slot)
        let name = action?.slotName ?? ""
        Section {
            HStack {
                if let action {
                    // The choices of several levels follow each other: each says which level it is made at.
                    CharacterGeneratorSlotTitle(
                        action: action, entry: run.entry(of: slot), count: run.count(of: slot), showsLevel: run.level > 1
                    )
                }
                Spacer()
                Button {
                    model.toggleLock(slot.id)
                } label: {
                    Image(systemName: isLocked ? "lock.fill" : "lock.open")
                }
                .accessibilityLabel(isLocked ? Text("Unlock \(name)", bundle: .module) : Text("Lock \(name)", bundle: .module))
                Button {
                    model.roll(slot.id)
                } label: {
                    Image(systemName: "dice")
                }
                .accessibilityLabel(Text("Roll \(name) Again", bundle: .module))
            }
            // Without a style of their own the whole row would press both buttons.
            .buttonStyle(.borderless)
            CharacterGeneratorSlotValue(model: model, run: run, slot: slot)
        }
    }
}

private struct CharacterGeneratorSlotTitle: View {
    let action: CharacterRuleAction
    /// The entry a sub-step chooses for.
    let entry: String?
    let count: Int
    let showsLevel: Bool

    var body: some View {
        VStack(alignment: .leading) {
            CharacterGeneratorSlotHeadline(step: action.step, count: count)
                .font(.headline)
            if let entry {
                Text(verbatim: entry)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if showsLevel {
                Text("Level \(action.level)", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CharacterGeneratorSlotHeadline: View {
    let step: RuleStep
    let count: Int

    var body: some View {
        switch step.kind {
        case .choice:
            if count > 1, !step.sumsToLevel {
                Text("\(step.name): choose \(count)", bundle: .module)
            } else {
                Text(verbatim: step.name)
            }
        case .spread:
            Text("\(step.amount) points, \(step.minimum) to \(step.maximum) each", bundle: .module)
        case .add:
            Text("Bonus \(step.amount, format: .number.sign(strategy: .always()))", bundle: .module)
        case .pool:
            Text("\(step.amount) points", bundle: .module)
        case .spend:
            Text("Spend \(step.name)", bundle: .module)
        case .take, .set, .formula, .blueprint, .group, .listEntry, .write:
            EmptyView()
        }
    }
}

/// What a choice gave, as the control that changes it.
private struct CharacterGeneratorSlotValue: View {
    let model: any CharacterRunEditing
    let run: CharacterRuleRun
    let slot: CharacterRuleRun.Slot

    var body: some View {
        switch run.results[slot.id] {
        case let .choice(chosen):
            let step = run.action(of: slot)?.step
            if step?.isOptional == false, step?.sumsToLevel == false, step?.countFrom.isEmpty == true, run.count(of: slot) <= 1 {
                CharacterGeneratorOptionPicker(options: run.options(of: slot), chosen: chosen.first ?? "") {
                    model.change(slot.id, to: .choice([$0]))
                }
            } else {
                CharacterGeneratorMultipleChoiceView(
                    offers: run.offers(of: slot), chosen: chosen,
                    limit: CharacterChoiceLimit(
                        count: run.count(of: slot), isCounted: step?.countFrom.isEmpty == false, levelBudget: run.levelBudget(of: slot)
                    )
                ) {
                    model.change(slot.id, to: .choice($0))
                }
            }
        case let .add(name):
            CharacterGeneratorOptionPicker(options: run.options(of: slot), chosen: name) {
                model.change(slot.id, to: .add($0))
            }
        case let .spread(values):
            if run.action(of: slot)?.step.kind == .spend {
                CharacterGeneratorSpendView(limits: run.pointLimits(of: slot), costs: run.costs(of: slot), bought: values) {
                    model.change(slot.id, to: .spread($0))
                }
            } else {
                CharacterGeneratorSpreadView(limits: run.pointLimits(of: slot), values: values) {
                    model.change(slot.id, to: .spread($0))
                }
            }
        case nil:
            Text("Nothing to choose from", bundle: .module)
                .foregroundStyle(.secondary)
        }
    }
}

/// Several entries of a choice: each with how often it is taken, in a list that opens.
private struct CharacterGeneratorMultipleChoiceView: View {
    let offers: [CharacterRuleRun.Offer]
    let chosen: [String]
    let limit: CharacterChoiceLimit
    let onChange: ([String]) -> Void

    var body: some View {
        DisclosureGroup {
            ForEach(offers) { offer in
                if offer.copies > 1 {
                    Stepper(value: times(of: offer.name), in: 0...maximum(of: offer)) {
                        LabeledContent {
                            Text(times(of: offer.name).wrappedValue, format: .number)
                                .monospacedDigit()
                        } label: {
                            CharacterGeneratorOfferLabel(offer: offer)
                        }
                    }
                } else {
                    Toggle(isOn: Binding { times(of: offer.name).wrappedValue > 0 } set: { times(of: offer.name).wrappedValue = $0 ? 1 : 0 }) {
                        CharacterGeneratorOfferLabel(offer: offer)
                    }
                    .disabled(times(of: offer.name).wrappedValue == 0 && !canTake(offer))
                }
            }
        } label: {
            if chosen.isEmpty {
                Text("None", bundle: .module)
                    .foregroundStyle(.secondary)
            } else {
                Text(verbatim: chosen.joined(separator: ", "))
            }
        }
        if let levelBudget = limit.levelBudget {
            Text("\(spentLevels) of \(levelBudget) levels are used.", bundle: .module)
                .font(.footnote)
                .foregroundStyle(spentLevels > levelBudget ? .orange : .secondary)
        }
    }

    private var spentLevels: Int {
        chosen.reduce(0) { total, name in total + (offers.first { $0.name == name }?.level ?? 1) }
    }

    private func canTake(_ offer: CharacterRuleRun.Offer) -> Bool {
        remaining(for: offer) > 0
    }

    /// How often more the entry can be chosen with what the others leave.
    private func remaining(for offer: CharacterRuleRun.Offer) -> Int {
        limit.remaining(level: offer.level, chosen: chosen.count, spentLevels: spentLevels)
    }

    private func maximum(of offer: CharacterRuleRun.Offer) -> Int {
        limit.maximum(taken: times(of: offer.name).wrappedValue, copies: offer.copies, remaining: remaining(for: offer))
    }

    private func times(of name: String) -> Binding<Int> {
        Binding {
            chosen.count { $0 == name }
        } set: { newValue in
            if let changed = limit.choosing(name, times: newValue, from: chosen) { onChange(changed) }
        }
    }
}

private struct CharacterGeneratorOfferLabel: View {
    let offer: CharacterRuleRun.Offer

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: offer.name)
            if let level = offer.level {
                Text("Level \(level)", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// What points buy: each value with its cost and how often it is bought.
private struct CharacterGeneratorSpendView: View {
    let limits: (total: Int, names: [(name: String, start: Int, maximum: Int)])
    let costs: [RuleStepCost]
    let bought: [String: Int]
    let onChange: ([String: Int]) -> Void

    var body: some View {
        ForEach(costs, id: \.name) { cost in
            Stepper(value: times(of: cost.name), in: 0...max(0, maximum(of: cost))) {
                LabeledContent {
                    Text("+\(bought[cost.name, default: 0])", bundle: .module)
                        .monospacedDigit()
                } label: {
                    VStack(alignment: .leading) {
                        Text(verbatim: cost.name)
                        Text("Cost: \(cost.cost)", bundle: .module)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        Text("\(spent) of \(limits.total) points are used.", bundle: .module)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private var spent: Int {
        costs.reduce(0) { $0 + $1.cost * bought[$1.name, default: 0] }
    }

    /// How often the value can be bought with the points the others leave.
    private func maximum(of cost: RuleStepCost) -> Int {
        let limit = limits.names.first { $0.name == cost.name }?.maximum ?? 0
        let own = bought[cost.name, default: 0]
        return min(limit, own + max(0, limits.total - spent) / max(1, cost.cost))
    }

    private func times(of name: String) -> Binding<Int> {
        Binding {
            bought[name, default: 0]
        } set: { newValue in
            var changed = bought
            changed[name] = newValue > 0 ? newValue : nil
            onChange(changed)
        }
    }
}

private struct CharacterGeneratorOptionPicker: View {
    let options: [String]
    let chosen: String
    let onChoose: (String) -> Void

    var body: some View {
        Picker(selection: Binding { chosen } set: { onChoose($0) }) {
            ForEach(options, id: \.self) { option in
                Text(verbatim: option).tag(option)
            }
        } label: {
            Text("Option", bundle: .module)
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

/// The points of a spread, one stepper for each name. A change may leave the total; the line under it says so.
private struct CharacterGeneratorSpreadView: View {
    let limits: (total: Int, names: [(name: String, start: Int, maximum: Int)])
    let values: [String: Int]
    let onChange: ([String: Int]) -> Void

    var body: some View {
        ForEach(limits.names, id: \.name) { entry in
            Stepper(value: value(of: entry.name), in: entry.start...max(entry.start, entry.maximum)) {
                LabeledContent {
                    Text(values[entry.name, default: entry.start], format: .number)
                        .monospacedDigit()
                } label: {
                    Text(verbatim: entry.name)
                }
            }
        }
        let spent = values.values.reduce(0, +)
        if spent != limits.total {
            Text("\(spent) of \(limits.total) points are used.", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }

    private func value(of name: String) -> Binding<Int> {
        Binding {
            values[name, default: 0]
        } set: { newValue in
            var changed = values
            changed[name] = newValue
            onChange(changed)
        }
    }
}

/// The entries of the Character as it will be saved.
private struct CharacterGeneratorValuesSection: View {
    let model: CharacterGeneratorModel

    var body: some View {
        let values = model.values
        let sheet = model.sheet
        Section {
            CharacterGeneratorFieldRows(fields: sheet.fields.filter { $0.group == nil }, values: values)
        } header: {
            Text("Character", bundle: .module)
        }
        ForEach(sheet.groups.filter { group in sheet.fields.contains { $0.group == group } }, id: \.self) { group in
            Section {
                CharacterGeneratorFieldRows(fields: sheet.fields.filter { $0.group == group }, values: values)
            } header: {
                Text(verbatim: group)
            }
        }
    }
}

private struct CharacterGeneratorFieldRows: View {
    let fields: [CharacterRuleSheet.Field]
    let values: [String: String]

    var body: some View {
        ForEach(fields) { field in
            LabeledContent {
                // A blueprint may hold a link: the preview shows its words.
                Text(verbatim: values[field.id]?.withoutLink() ?? "")
                    .monospacedDigit()
            } label: {
                Text(verbatim: field.name)
            }
            .foregroundStyle(field.expression == nil ? .primary : .secondary)
        }
    }
}

#endif
