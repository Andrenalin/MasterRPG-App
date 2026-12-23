// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import MapRPG
import SwiftUI

/// "New Adventure from Generator": the questions, then the outline to correct. While the model writes or the places are
/// made, a progress view covers the screen.
struct AdventureGeneratorView: View {
    @Bindable var model: AdventureGeneratorModel

    var body: some View {
        ManagedNavigationStack(name: "AdventureGenerator") {
            Group {
                if model.showsOutline {
                    AdventureOutlineView(model: model)
                } else {
                    AdventureQuestionsView(model: model)
                }
            }
            .disabled(model.isBusy)
            .overlay {
                if model.isBusy {
                    AdventureGeneratorBusyView(model: model)
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy)
    }
}

private struct AdventureQuestionsView: View {
    @Bindable var model: AdventureGeneratorModel

    var body: some View {
        Form {
            Section {
                Picker(selection: $model.settings.kind) {
                    ForEach(AdventureGeneratorKind.allCases) { kind in
                        Label {
                            Text(kind.title)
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
                    ForEach(AdventureGeneratorStart.allCases) { start in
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
        }
        .formStyle(.grouped)
        .navigationTitle(model.settings.coMaster == nil ? Text("New Adventure", bundle: .module) : Text("New Solo Game", bundle: .module))
        .navigationBarTitleDisplayModeAll(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) {
                    model.cancelAsking()
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .accessibilityLabel(Text("Cancel", bundle: .module))
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    model.createOutline()
                } label: {
                    Text("Write Outline", bundle: .module)
                }
                .disabled(!model.canCreateOutline)
            }
        }
    }
}

/// The questions only a Co-Master game asks: how long it should take and who plays.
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
        } footer: {
            Text("The hours decide how many places there are and how big they are. The number of players limits how many creatures stand in a room.", bundle: .module)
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
            OutputLanguagePickerView(selectedLanguage: $model.settings.language)
        } footer: {
            Text("The on-device model is private and works offline, but it is small. Private Cloud Compute writes better and longer outlines; Apple cannot see what is sent.", bundle: .module)
        }
    }
}

private extension AdventureWriterModel {
    var title: LocalizedStringResource {
        switch self {
        case .onDevice: LocalizedStringResource("On Device", bundle: .module)
        case .privateCloud: LocalizedStringResource("Private Cloud Compute", bundle: .module)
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
                .disabled(model.isBusy)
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
                ForEach(MapPlaces.choices, id: \.name) { place in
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
            Text("Writing the first decision…", bundle: .module)
        case .saving:
            Text("Saving the adventure…", bundle: .module)
        case .describing:
            Text("Describing what was made (\(progress.completed) of \(progress.total))…", bundle: .module)
        }
    }
}

#endif
