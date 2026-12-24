// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI

/// The questions of "Generate Map", with the place they describe drawn below.
struct MapGeneratorView: View {
    @Bindable var model: MapGeneratorModel

    var body: some View {
        ManagedNavigationStack(name: "MapGenerator") {
            Form {
                MapGeneratorQuestionsView(model: model)
                MapGeneratorPreviewSection(model: model)
            }
            .formStyle(.grouped)
            .disabled(model.isBusy)
            .overlay {
                if model.isBusy {
                    MapGeneratorBusyView(model: model)
                }
            }
            .navigationTitle(Text("Generate Map", bundle: .module))
            .navigationBarTitleDisplayModeAll(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        model.cancelAsking()
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .accessibilityLabel(Text("Cancel", bundle: .module))
                    .disabled(model.isBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.create()
                    } label: {
                        Text("Create", bundle: .module)
                    }
                    .disabled(model.isBusy || model.result == nil)
                }
            }
        }
        .onChange(of: model.settings) {
            model.settingsChanged()
        }
        .interactiveDismissDisabled(model.isBusy)
        .alert(
            Text("The Map Was Created", bundle: .module),
            isPresented: Binding(get: { model.unwrittenRooms > 0 }, set: { if !$0 { model.acknowledgeUnwrittenRooms() } })
        ) {
            Button {
                model.acknowledgeUnwrittenRooms()
            } label: {
                Text("OK", bundle: .module)
            }
        } message: {
            if let failure = model.writerFailure {
                Text("\(model.unwrittenRooms) rooms kept the generator's own names and descriptions, because the model could not write them: \(failure)", bundle: .module)
            } else {
                Text("\(model.unwrittenRooms) rooms kept the generator's own names and descriptions, because the model could not write them.", bundle: .module)
            }
        }
    }
}

private struct MapGeneratorQuestionsView: View {
    @Bindable var model: MapGeneratorModel

    var body: some View {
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
            Picker(selection: $model.settings.structure) {
                ForEach(model.structures) { structure in
                    Label {
                        Text(structure.title(in: model.settings.period))
                    } icon: {
                        Image(systemName: structure.systemImage)
                    }
                    .tag(structure)
                }
            } label: {
                Text("Kind of Place", bundle: .module)
            }
            Picker(selection: $model.settings.purpose) {
                ForEach(model.purposes) { purpose in
                    Label {
                        Text(purpose.title)
                    } icon: {
                        Image(systemName: purpose.systemImage)
                    }
                    .tag(purpose)
                }
            } label: {
                Text("Purpose", bundle: .module)
            }
            Picker(selection: $model.settings.condition) {
                ForEach(MapGeneratorCondition.allCases) { condition in
                    Text(condition.title).tag(condition)
                }
            } label: {
                Text("Condition", bundle: .module)
            }
        }
        Section {
            Stepper(value: $model.settings.roomCount, in: MapGeneratorSettings.roomCountRange) {
                Text("Rooms: \(model.settings.roomCount)", bundle: .module)
            }
            if model.settings.maximumFloors > 1 {
                Stepper(value: $model.settings.floors, in: 1...model.settings.maximumFloors) {
                    Text("Floors: \(model.settings.floors)", bundle: .module)
                }
            }
            if model.settings.structure == .building {
                Picker(selection: $model.settings.buildingShape) {
                    ForEach(MapGeneratorBuildingShape.allCases) { shape in
                        Text(shape.title).tag(shape)
                    }
                } label: {
                    Text("Shape", bundle: .module)
                }
                if model.settings.period == .fantasy {
                    Toggle(isOn: $model.settings.hasTowers) {
                        Text("Towers", bundle: .module)
                    }
                }
                if model.settings.canHaveCellar {
                    Toggle(isOn: $model.settings.hasCellar) {
                        Text("Cellar", bundle: .module)
                    }
                }
            }
            if model.settings.structure != .building {
                Picker(selection: $model.settings.flow) {
                    ForEach(MapGeneratorFlow.allCases) { flow in
                        Text(flow.title).tag(flow)
                    }
                } label: {
                    Text("Layout", bundle: .module)
                }
                Picker(selection: $model.settings.loops) {
                    ForEach(MapGeneratorLoops.allCases) { loops in
                        Text(loops.title).tag(loops)
                    }
                } label: {
                    Text("Extra Connections", bundle: .module)
                }
            }
            if model.settings.structure != .cave {
                Toggle(isOn: $model.settings.hasSecretDoors) {
                    Text("Secret Doors", bundle: .module)
                }
            }
            Picker(selection: $model.settings.floorStyle) {
                Text(MapGeneratorFloorStyle.automatic.title).tag(MapGeneratorFloorStyle.automatic)
                ForEach(MapGeneratorFloorTexture.Category.allCases) { category in
                    Section {
                        ForEach(category.textures) { texture in
                            Text(texture.title).tag(MapGeneratorFloorStyle.texture(texture))
                        }
                    } header: {
                        Text(category.title)
                    }
                }
            } label: {
                Text("Floor", bundle: .module)
            }
            Toggle(isOn: $model.settings.showsGrid) {
                Text("Grid", bundle: .module)
            }
            if model.settings.structure != .cave {
                Toggle(isOn: $model.settings.furnishes) {
                    Text("Furniture", bundle: .module)
                }
            }
            if model.settings.structure == .dungeon {
                Toggle(isOn: $model.settings.hasSealedRooms) {
                    Text("Sealed Rooms", bundle: .module)
                }
            }
        }
        Section {
            TextField(text: $model.settings.idea, axis: .vertical) {
                Text("Idea", bundle: .module)
            }
            if MapGeneratorModel.isWriterAvailable {
                Toggle(isOn: $model.usesWriter) {
                    Text("Write Names and Descriptions with Apple Intelligence", bundle: .module)
                }
                if model.usesWriter {
                    // The writer takes both models it has, so only a language neither writes is marked.
                    OutputLanguagePickerView(
                        selectedLanguage: $model.language, model: MapRoomWriter.isPrivateCloudAvailable ? .privateCloud : .onDevice
                    )
                }
            }
        } footer: {
            Text("The idea is only read when the names and descriptions are written. The layout does not depend on it.", bundle: .module)
        }
    }
}

private struct MapGeneratorPreviewSection: View {
    let model: MapGeneratorModel

    var body: some View {
        Section {
            if let result = model.result, let layout = model.layout {
                MapGeneratorPreviewView(layout: layout, picture: result.picture)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(result.summary))
                Text(result.summary)
            } else {
                ProgressView()
            }
            Button {
                model.shuffle()
            } label: {
                Label {
                    Text("Another Layout", bundle: .module)
                } icon: {
                    Image(systemName: "dice")
                }
            }
        } header: {
            Text(model.result?.title ?? "")
        }
    }
}

/// The place drawn to the width it has.
private struct MapGeneratorPreviewView: View {
    let layout: RoomScanLayout
    let picture: MapGeneratorPicture

    var body: some View {
        GeometryReader { proxy in
            let scale = layout.canvasSize.width > 0 ? proxy.size.width / layout.canvasSize.width : 1
            MapGeneratorFloorPlanView(layout: layout, picture: picture, scale: scale)
                .frame(width: proxy.size.width, height: layout.canvasSize.height * scale, alignment: .topLeading)
        }
        .aspectRatio(layout.canvasSize, contentMode: .fit)
    }
}

/// Shown over the questions while the models write and the map is saved.
private struct MapGeneratorBusyView: View {
    let model: MapGeneratorModel

    var body: some View {
        VStack {
            ProgressView {
                if model.phase == .writing {
                    Text("Writing the rooms…", bundle: .module)
                } else {
                    Text("Creating the map…", bundle: .module)
                }
            }
            if model.phase == .writing {
                Button(role: .cancel) {
                    model.cancelWriting()
                } label: {
                    Text("Cancel", bundle: .module)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }
}

#endif
