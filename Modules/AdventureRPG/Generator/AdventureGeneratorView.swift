// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import MapRPG
import SwiftUI
import TableRPG

/// "New Adventure from Generator": the questions, then the outline to correct. While the model writes or the places are
/// made, a progress view covers the screen.
struct AdventureGeneratorView: View {
    @Bindable var model: AdventureGeneratorModel
    /// Where the template Character is chosen from.
    let characterRoot: CharacterRootModel

    var body: some View {
        ManagedNavigationStack(name: "AdventureGenerator") {
            Group {
                if model.showsOutline {
                    AdventureOutlineView(model: model)
                } else {
                    AdventureQuestionsView(model: model, characterRoot: characterRoot)
                }
            }
            .disabled(model.isBusy)
            .overlay {
                if model.isBusy {
                    AdventureGeneratorBusyView(model: model)
                }
            }
            // The alerts stand in the sheet: one on the view below would compete with the sheet closing.
            .modifier(AdventureGeneratorAlerts(model: model))
        }
        .interactiveDismissDisabled(!isDismissible)
    }

    /// Not while the model works, not while a message is up, and not with changes to the outline that would be lost.
    private var isDismissible: Bool {
        switch model.phase {
        case .asking, .reviewing: !model.hasOutlineEdits
        default: false
        }
    }
}

/// What went wrong, and what is missing from a finished Adventure.
private struct AdventureGeneratorAlerts: ViewModifier {
    @Bindable var model: AdventureGeneratorModel

    func body(content: Content) -> some View {
        content
            .alert(failureTitle, isPresented: isFailed) {
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: {
                failureMessage
            }
            .alert(
                Text("Parts Are Missing", bundle: .module),
                isPresented: Binding(get: { model.missingParts != nil }, set: { if !$0 { model.acknowledgeMissingParts() } }),
                presenting: model.missingParts
            ) { _ in
                Button {} label: {
                    Text("Open Adventure", bundle: .module)
                }
            } message: { missing in
                Text(missing)
            }
            .alert(Text("The place could not be written again", bundle: .module), isPresented: $model.rewriteFailed) {
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            }
    }

    private var isFailed: Binding<Bool> {
        Binding(get: { if case .failed = model.phase { true } else { false } }, set: { if !$0 { model.dismissFailure() } })
    }

    private var failureTitle: Text {
        if case .failed(.build) = model.phase {
            Text("The adventure could not be created", bundle: .module)
        } else {
            Text("No outline", bundle: .module)
        }
    }

    private var failureMessage: Text {
        if let reason = model.failureReason {
            Text(reason)
        } else if case .failed(.build) = model.phase {
            Text("A place could not be saved. Nothing was added to your library.", bundle: .module)
        } else {
            Text("The model gave no usable outline. Try again, or choose the other model.", bundle: .module)
        }
    }
}

private struct AdventureQuestionsView: View {
    @Bindable var model: AdventureGeneratorModel
    let characterRoot: CharacterRootModel
    /// Asked before changes to the outline are dropped.
    @State private var confirmsNewOutline = false
    @State private var confirmsCancel = false

    var body: some View {
        Form {
            if model.outline != nil {
                Section {
                    Button {
                        model.returnToOutline()
                    } label: {
                        Text("Return to Outline", bundle: .module)
                    }
                }
            }
            Section {
                Picker(selection: $model.settings.period) {
                    ForEach(MapPeriod.allCases) { period in
                        Label {
                            Text(period.title)
                        } icon: {
                            Image(systemName: period.systemImage)
                        }
                        .tag(period)
                    }
                } label: {
                    Text("Time Period", bundle: .module)
                }
                Picker(selection: $model.settings.kind) {
                    ForEach(AdventureGeneratorKind.allCases) { kind in
                        Label {
                            Text(kind.title(in: model.settings.period))
                        } icon: {
                            Image(systemName: kind.systemImage)
                        }
                        .tag(kind)
                    }
                } label: {
                    Text("Kind of Adventure", bundle: .module)
                }
                Picker(selection: $model.settings.tone) {
                    ForEach(AdventureGeneratorTone.allCases) { tone in
                        Text(tone.title).tag(tone)
                    }
                } label: {
                    Text("Tone", bundle: .module)
                }
                Picker(selection: $model.settings.danger) {
                    ForEach(AdventureGeneratorDanger.allCases) { danger in
                        Text(danger.title).tag(danger)
                    }
                } label: {
                    Text("Danger", bundle: .module)
                }
            }
            if let coMaster = Binding($model.settings.coMaster) {
                AdventureCoMasterSection(settings: coMaster)
            } else {
                Section {
                    Stepper(value: $model.settings.locationCount, in: AdventureGeneratorSettings.locationCountRange) {
                        Text("Places: \(model.settings.locationCount)", bundle: .module)
                    }
                    Picker(selection: $model.settings.size) {
                        ForEach(AdventureGeneratorSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    } label: {
                        Text("Size of the Places", bundle: .module)
                    }
                }
            }
            Section {
                Picker(selection: $model.settings.start) {
                    ForEach(AdventureGeneratorStart.choices(in: model.settings.period)) { start in
                        Text(start.title).tag(start)
                    }
                } label: {
                    Text("Start", bundle: .module)
                }
            }
            Section {
                TextField(text: $model.settings.idea, axis: .vertical) {
                    Text("Your Idea", bundle: .module)
                }
                .lineLimit(2...6)
            } header: {
                Text("Idea", bundle: .module)
            } footer: {
                Text("Optional: a few words about the story. The model reads them when it writes the outline.", bundle: .module)
            }
            AdventureModelSection(model: model)
            AdventureFolderSection(model: model)
            if model.settings.coMaster != nil, !model.tableFolders.isEmpty {
                AdventureTableFolderSection(model: model)
            }
            AdventurePeopleSection(model: model, characterRoot: characterRoot)
        }
        .formStyle(.grouped)
        .navigationTitle(model.settings.coMaster == nil ? Text("New Adventure", bundle: .module) : Text("New Solo Game", bundle: .module))
        .navigationBarTitleDisplayModeAll(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    if model.hasOutlineEdits { confirmsCancel = true } else { model.cancelAsking() }
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .accessibilityLabel(Text("Cancel", bundle: .module))
                .confirmationDialog(Text("Discard your changes to the outline?", bundle: .module), isPresented: $confirmsCancel) {
                    Button(role: .destructive) {
                        model.cancelAsking()
                    } label: {
                        Text("Discard", bundle: .module)
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    if model.hasOutlineEdits { confirmsNewOutline = true } else { model.createOutline() }
                } label: {
                    Text("Write Outline", bundle: .module)
                }
                .disabled(!model.canCreateOutline)
                .confirmationDialog(Text("A new outline replaces your changes.", bundle: .module), isPresented: $confirmsNewOutline) {
                    Button(role: .destructive) {
                        model.createOutline()
                    } label: {
                        Text("Write New Outline", bundle: .module)
                    }
                }
            }
        }
    }
}

/// The questions only a Co-Master game asks: how long it should take and who plays.
/// The character Rules the new people of the story are made with, and the template of the new Characters.
private struct AdventurePeopleSection: View {
    @Bindable var model: AdventureGeneratorModel
    let characterRoot: CharacterRootModel

    var body: some View {
        Section {
            CharacterTemplateChoiceView(
                root: characterRoot,
                name: model.templateName,
                note: Text("New people, monsters and animals get the entries, groups, formulas and dice of the template. A Creation Rule fills in the values of people; all other values stay empty.", bundle: .module)
            ) {
                model.chooseTemplate($0)
            }
            if !model.creationRules.isEmpty {
                Picker(selection: $model.settings.creationRuleId) {
                    Text("None", bundle: .module).tag(UUID?.none)
                    ForEach(model.creationRules) { rule in
                        Text(rule.name).tag(Optional(rule.id))
                    }
                } label: {
                    Text("Creation Rule", bundle: .module)
                }
            }
            if model.settings.creationRuleId != nil {
                if !model.levelUpRules.isEmpty {
                    Picker(selection: $model.settings.levelUpRuleId) {
                        Text("None", bundle: .module).tag(UUID?.none)
                        ForEach(model.levelUpRules) { rule in
                            Text(rule.name).tag(Optional(rule.id))
                        }
                    } label: {
                        Text("Level-Up Rule", bundle: .module)
                    }
                }
                // A Solo Game has its party level above.
                if model.settings.coMaster == nil {
                    Stepper(value: $model.settings.partyLevel, in: 1...AdventurePerson.highestLevel) {
                        Text("Party Level: \(model.settings.partyLevel)", bundle: .module)
                    }
                }
            }
        } header: {
            Text("People", bundle: .module)
        } footer: {
            if !model.creationRules.isEmpty {
                Text("New people of the story are made from these Rules by the chosen model. Foes are about as strong as the party, others as strong as they matter, unless the story says more. Monsters and animals come from the folders.", bundle: .module)
            }
        }
    }
}

private struct AdventureCoMasterSection: View {
    @Binding var settings: CoMasterSettings

    var body: some View {
        Section {
            Stepper(value: $settings.hours, in: CoMasterPlan.hoursRange) {
                Text("Hours of Play: \(settings.hours)", bundle: .module)
            }
            Stepper(value: $settings.party.players, in: CoMasterParty.playerRange) {
                Text("Players: \(settings.party.players)", bundle: .module)
            }
            Stepper(value: $settings.party.level, in: CoMasterParty.levelRange) {
                Text("Party Level: \(settings.party.level)", bundle: .module)
            }
            Picker(selection: $settings.story) {
                ForEach(CoMasterStoryAmount.allCases) { amount in
                    Text(amount.title).tag(amount)
                }
            } label: {
                Text("Story", bundle: .module)
            }
        } footer: {
            Text("The hours decide how many places there are and how big they are. The number of players limits how many creatures stand in a room. A richer story has more conversations, checks and events on the road.", bundle: .module)
        }
    }
}

/// Which model writes: the game master chooses.
private struct AdventureModelSection: View {
    @Bindable var model: AdventureGeneratorModel

    var body: some View {
        Section {
            if model.availableModels.isEmpty {
                Text("No language model is available on this device. Turn on Apple Intelligence in Settings.", bundle: .module)
            } else {
                Picker(selection: $model.settings.model) {
                    ForEach(model.availableModels) { writer in
                        Text(writer.title).tag(writer)
                    }
                } label: {
                    Text("Model", bundle: .module)
                }
            }
            OutputLanguagePickerView(selectedLanguage: $model.settings.language, model: model.settings.model)
        } footer: {
            Text("The on-device model is private and works offline, but it is small. Private Cloud Compute writes better and longer outlines; Apple cannot see what is sent.", bundle: .module)
        }
    }
}

/// The Character folders the creatures and people come from.
private struct AdventureFolderSection: View {
    @Bindable var model: AdventureGeneratorModel

    var body: some View {
        Section {
            if model.folders.isEmpty {
                Text("There are no Character folders yet. The creatures will be made new.", bundle: .module)
            }
            ForEach(model.folders) { folder in
                Toggle(isOn: Binding(get: { model.settings.folderIds.contains(folder.id) }, set: { _ in model.toggleFolder(folder.id) })) {
                    LabeledContent {
                        Text(folder.count, format: .number)
                    } label: {
                        Text(folder.name)
                    }
                }
            }
        } header: {
            Text("Creatures and People", bundle: .module)
        } footer: {
            Text("The adventure uses the Characters of the folders you tick, and makes simple new ones where none fits.", bundle: .module)
        }
    }
}

/// The Table folders a Solo Game takes its loot from.
private struct AdventureTableFolderSection: View {
    @Bindable var model: AdventureGeneratorModel

    var body: some View {
        Section {
            ForEach(model.tableFolders) { folder in
                Toggle(isOn: Binding(get: { model.settings.tableFolderIds.contains(folder.id) }, set: { _ in model.toggleTableFolder(folder.id) })) {
                    LabeledContent {
                        Text(folder.count, format: .number)
                    } label: {
                        Text(folder.name)
                    }
                }
            }
        } header: {
            Text("Loot", bundle: .module)
        } footer: {
            Text("Where a Table of the folders you tick fits a place, the story links it. For the other places new loot Tables are written.", bundle: .module)
        }
    }
}

/// The outline of the adventure: the game master corrects it before anything is made.
private struct AdventureOutlineView: View {
    @Bindable var model: AdventureGeneratorModel

    var body: some View {
        Form {
            if let outline = Binding($model.outline) {
                Section {
                    AdventureLabeledTextField(title: LocalizedStringResource("Title", bundle: .module), text: outline.title, lines: 1...3)
                    AdventureLabeledTextField(title: LocalizedStringResource("Hook", bundle: .module), text: outline.hook, lines: 2...8)
                    AdventureLabeledTextField(title: LocalizedStringResource("Ending", bundle: .module), text: outline.ending, lines: 2...8)
                }
                ForEach(Array(outline.locations.enumerated()), id: \.element.id) { index, location in
                    AdventureLocationSection(model: model, location: location, index: index)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("Outline", bundle: .module))
        .navigationBarTitleDisplayModeAll(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    model.backToQuestions()
                } label: {
                    Text("Back", bundle: .module)
                }
                .disabled(model.isBusy || model.rewritingIndex != nil)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    model.create()
                } label: {
                    Text("Create", bundle: .module)
                }
                .disabled(model.isBusy || model.rewritingIndex != nil)
            }
        }
    }
}

private struct AdventureLocationSection: View {
    let model: AdventureGeneratorModel
    @Binding var location: AdventureOutline.Location
    let index: Int

    var body: some View {
        Section {
            Picker(selection: $location.place) {
                ForEach(MapPlaces.choices(in: model.settings.period), id: \.name) { place in
                    Text(MapPlaces.title(of: place.name)).tag(place.name)
                }
            } label: {
                Text("Kind of Place", bundle: .module)
            }
            AdventureLabeledTextField(title: LocalizedStringResource("Name", bundle: .module), text: $location.name, lines: 1...2)
            AdventureLabeledTextField(title: LocalizedStringResource("What Happens", bundle: .module), text: $location.summary, lines: 2...8)
            AdventureLabeledTextField(title: LocalizedStringResource("Foes and People", bundle: .module), text: $location.foes, lines: 1...4)
            AdventureLabeledTextField(title: LocalizedStringResource("Clue or Item", bundle: .module), text: $location.clue, lines: 1...4)
            HStack {
                Button {
                    model.rewriteLocation(at: index)
                } label: {
                    Label {
                        Text("Write Again", bundle: .module)
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(model.rewritingIndex != nil)
                Spacer()
                if model.rewritingIndex == index {
                    ProgressView()
                }
                if (model.outline?.locations.count ?? 0) > 1 {
                    Button(role: .destructive) {
                        model.removeLocation(at: index)
                    } label: {
                        Label {
                            Text("Remove", bundle: .module)
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                    .disabled(model.rewritingIndex != nil)
                }
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Place \(index + 1)", bundle: .module)
        }
    }
}

/// A text field with its name above it: in a grouped form a filled field shows no placeholder.
private struct AdventureLabeledTextField: View {
    let title: LocalizedStringResource
    @Binding var text: String
    let lines: ClosedRange<Int>

    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(text: $text, axis: .vertical) {
                Text(title)
            }
            .lineLimit(lines)
        }
    }
}

private struct AdventureGeneratorBusyView: View {
    let model: AdventureGeneratorModel

    var body: some View {
        VStack {
            ProgressView()
            progressText
            Button(role: .cancel) {
                if case .building = model.phase { model.cancelBuilding() } else { model.cancelOutlining() }
            } label: {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }

    @ViewBuilder private var progressText: some View {
        if case let .building(progress) = model.phase {
            AdventureGeneratorProgressText(progress: progress)
        } else {
            Text("Writing the outline…", bundle: .module)
        }
    }
}

private struct AdventureGeneratorProgressText: View {
    let progress: AdventureGeneratorProgress

    var body: some View {
        switch progress.step {
        case let .placing(name):
            Text("Making \(name) (\(progress.completed + 1) of \(progress.total))…", bundle: .module)
        case .creatures:
            Text("Making the creatures…", bundle: .module)
        case .loot:
            Text("Writing the loot…", bundle: .module)
        case .story:
            Text("Writing the story…", bundle: .module)
        case .saving:
            Text("Saving the adventure…", bundle: .module)
        case .describing:
            Text("Describing what was made (\(progress.completed) of \(progress.total))…", bundle: .module)
        }
    }
}

#endif
