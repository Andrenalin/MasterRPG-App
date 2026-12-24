// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The questions of "Generate Village or City", with the place they describe drawn above.
struct MapSettlementView: View {
    @Bindable var model: MapSettlementModel

    var body: some View {
        ManagedNavigationStack(name: "MapSettlement") {
            Form {
                MapSettlementPreviewSection(model: model)
                MapSettlementQuestionsView(model: model)
                MapWriterSectionView(idea: $model.settings.idea, writer: $model.writer, language: $model.language)
            }
            .formStyle(.grouped)
            .disabled(model.isBusy)
            .overlay {
                if model.isBusy {
                    MapPlacesBusyView(isWriting: model.phase == .writing, cancel: model.cancelWriting)
                }
            }
            .navigationTitle(Text("Generate Village or City", bundle: .module))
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
        .modifier(MapUnwrittenPlacesAlert(
            count: model.unwrittenPlaces, failure: model.writerFailure, acknowledge: model.acknowledgeUnwrittenPlaces
        ))
    }
}

private struct MapSettlementPreviewSection: View {
    let model: MapSettlementModel

    var body: some View {
        Section {
            if let preview = model.preview {
                Image(preview, scale: 1, label: Text("Preview of the village or city", bundle: .module))
                    .resizable()
                    .scaledToFit()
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
        }
    }
}

private struct MapSettlementQuestionsView: View {
    @Bindable var model: MapSettlementModel

    var body: some View {
        Section {
            Picker(selection: $model.settings.kind) {
                ForEach(MapSettlementKind.allCases) { kind in
                    Label {
                        Text(kind.title)
                    } icon: {
                        Image(systemName: kind.systemImage)
                    }
                    .tag(kind)
                }
            } label: {
                Text("Kind of Place", bundle: .module)
            }
            Picker(selection: $model.settings.size) {
                ForEach(MapLandscapeSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            } label: {
                Text("Size", bundle: .module)
            }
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
            Picker(selection: $model.settings.layout) {
                ForEach(MapSettlementLayout.choices(for: model.settings.period)) { layout in
                    Text(layout.title).tag(layout)
                }
            } label: {
                Text("Streets", bundle: .module)
            }
            Picker(selection: $model.settings.look) {
                ForEach(MapSettlementLook.allCases) { look in
                    Text(look.title).tag(look)
                }
            } label: {
                Text("Look", bundle: .module)
            }
        } footer: {
            Text("About \(model.settings.buildingCount) buildings.", bundle: .module)
        }
        Section {
            Picker(selection: $model.settings.water) {
                ForEach(MapSettlementWater.allCases) { water in
                    Text(water.title).tag(water)
                }
            } label: {
                Text("Water", bundle: .module)
            }
            Toggle(isOn: $model.settings.hasWall) {
                Text("Town Wall with Gates", bundle: .module)
            }
            Toggle(isOn: $model.settings.hasMarket) {
                Text("Market Square", bundle: .module)
            }
            Toggle(isOn: $model.settings.hasFields) {
                Text("Fields Around", bundle: .module)
            }
            Toggle(isOn: $model.settings.hasParks) {
                Text("Parks and Gardens", bundle: .module)
            }
            if model.settings.kind == .city {
                Toggle(isOn: $model.settings.hasSlums) {
                    Text("Slum Quarter", bundle: .module)
                }
            }
            TextField(text: $model.settings.name) {
                Text("Name", bundle: .module)
            }
        }
        Section {
            Toggle(isOn: $model.settings.showsNumbers) {
                Text("Numbers on Buildings", bundle: .module)
            }
            Toggle(isOn: $model.settings.showsOutlines) {
                Text("Outlines on Buildings", bundle: .module)
            }
        } header: {
            Text("Drawing", bundle: .module)
        }
    }
}

/// Shown over the questions while the model writes and the map is saved.
struct MapPlacesBusyView: View {
    let isWriting: Bool
    let cancel: () -> Void

    var body: some View {
        VStack {
            ProgressView {
                if isWriting {
                    Text("Writing the places…", bundle: .module)
                } else {
                    Text("Creating the map…", bundle: .module)
                }
            }
            if isWriting {
                Button(role: .cancel, action: cancel) {
                    Text("Cancel", bundle: .module)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }
}

/// Tells that the map was made but the model did not write every place.
struct MapUnwrittenPlacesAlert: ViewModifier {
    let count: Int
    let failure: String?
    let acknowledge: () -> Void

    func body(content: Content) -> some View {
        content.alert(
            Text("The Map Was Created", bundle: .module),
            isPresented: Binding(get: { count > 0 }, set: { if !$0 { acknowledge() } })
        ) {
            Button {
                acknowledge()
            } label: {
                Text("OK", bundle: .module)
            }
        } message: {
            if let failure {
                Text("\(count) places kept the generator's own names and descriptions, because the model could not write them: \(failure)", bundle: .module)
            } else {
                Text("\(count) places kept the generator's own names and descriptions, because the model could not write them.", bundle: .module)
            }
        }
    }
}

/// Presents "New Village or City from Generator…": the questions with their preview, then the new map opens, or an alert
/// tells that it could not be saved.
struct MapSettlementPresentationModifier: ViewModifier {
    let model: MapSettlementModel
    /// Opens the new map; `nil` routes to it in the Map list.
    var open: (@MainActor (UUID) -> Void)?

    @Environment(\.routeActions) private var routeActions

    func body(content: Content) -> some View {
        content
            .sizedSheet(isPresented: isAsking, idealSize: .pickerSheet) {
                MapSettlementView(model: model)
            }
            .onChange(of: model.mapIdToOpen) { _, mapId in
                guard let mapId else { return }
                if let open { open(mapId) } else { routeActions.routePage(.map, mapId, nil) }
                model.dismissResult()
            }
            .alert(
                Text("The map could not be created", bundle: .module),
                isPresented: isFailed
            ) {
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: {
                Text("The generated map could not be saved. Nothing was added to your library.", bundle: .module)
            }
    }

    private var isAsking: Binding<Bool> {
        // The sheet stays up until the new map is opened behind it, so the navigation does not race its dismissal. It also stays
        // while the note about unwritten places is up.
        Binding(
            get: { model.isAsking || model.mapIdToOpen != nil || model.unwrittenPlaces > 0 },
            set: { if !$0 { model.cancelAsking() } }
        )
    }

    private var isFailed: Binding<Bool> {
        Binding(get: { model.phase == .failed }, set: { if !$0 { model.dismissResult() } })
    }
}

#endif
