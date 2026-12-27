// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// The questions of "Generate Landscape", with the land they describe drawn above.
struct MapLandscapeView: View {
    @Bindable var model: MapLandscapeModel

    var body: some View {
        ManagedNavigationStack(name: "MapLandscape") {
            Form {
                MapLandscapePreviewSection(model: model)
                MapLandscapeQuestionsView(model: model)
                if model.hasPlaces {
                    MapWriterSectionView(idea: $model.idea, writer: $model.writer, language: $model.language)
                }
            }
            .formStyle(.grouped)
            .disabled(model.isBusy)
            .overlay {
                if model.isBusy {
                    MapPlacesBusyView(isWriting: model.phase == .writing, cancel: model.cancelWriting)
                }
            }
            .navigationTitle(model.isWorld ? Text("Generate World", bundle: .module) : Text("Generate Landscape", bundle: .module))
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

private struct MapLandscapePreviewSection: View {
    let model: MapLandscapeModel

    var body: some View {
        Section {
            if let preview = model.preview {
                Image(preview, scale: 1, label: Text("Preview of the landscape", bundle: .module))
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView()
            }
            if model.canShuffle {
                Button {
                    model.shuffle()
                } label: {
                    Label {
                        Text("Another Landscape", bundle: .module)
                    } icon: {
                        Image(systemName: "dice")
                    }
                }
            }
        }
    }
}

private struct MapLandscapeQuestionsView: View {
    @Bindable var model: MapLandscapeModel

    var body: some View {
        Section {
            Picker(selection: Binding(
                get: { model.settings.kind },
                // A kind chosen by hand is taken as it is, without the climate of the map above.
                set: { model.settings.kind = $0; model.settings.climate = nil }
            )) {
                ForEach(MapLandscapeKind.allCases) { kind in
                    Label {
                        Text(kind.title)
                    } icon: {
                        Image(systemName: kind.systemImage)
                    }
                    .tag(kind)
                }
            } label: {
                Text("Landscape", bundle: .module)
            }
            .disabled(model.keepsLand)
            Picker(selection: $model.settings.look) {
                ForEach(MapLandscapeLook.allCases) { look in
                    Text(look.title).tag(look)
                }
            } label: {
                Text("Look", bundle: .module)
            }
            .disabled(model.keepsLand)
            Picker(selection: $model.settings.scale) {
                ForEach(MapLandscapeScale.allCases) { scale in
                    Text(scale.title).tag(scale)
                }
            } label: {
                Text("Scale", bundle: .module)
            }
            .disabled(model.origin != nil || model.isWorld)
            Picker(selection: $model.settings.size) {
                ForEach(MapLandscapeSize.allCases) { size in
                    Text("\(Text(size.title)) (\(size.hexes.columns) × \(size.hexes.rows))", bundle: .module).tag(size)
                }
            } label: {
                Text("Size", bundle: .module)
            }
            .disabled(model.keepsSize)
            Picker(selection: $model.settings.relief) {
                ForEach(MapLandscapeRelief.allCases) { relief in
                    Text(relief.title).tag(relief)
                }
            } label: {
                Text("Heights", bundle: .module)
            }
            .disabled(model.keepsLand)
        } footer: {
            switch model.settings.scale {
            case .world: Text("Each hex is about 50 km: mountains, great rivers and cities.", bundle: .module)
            case .region: Text("Each hex is a stretch of land: forests, rivers and settlements.", bundle: .module)
            case .local: Text("Each hex is about 500 m: woods, streams and tracks.", bundle: .module)
            case .battlefield: Text("Each hex is a step of 1.5 m: single trees, boulders and streams.", bundle: .module)
            }
        }
        Section {
            Toggle(isOn: $model.settings.hasRivers) {
                if model.settings.kind == .desert {
                    Text("Dry River Beds", bundle: .module)
                } else {
                    Text("Rivers", bundle: .module)
                }
            }
            .disabled(model.keepsLand)
            Toggle(isOn: $model.settings.hasRoads) {
                if model.settings.scale.hasSettlements {
                    Text("Settlements and Roads", bundle: .module)
                } else {
                    Text("Path", bundle: .module)
                }
            }
            .disabled(model.keepsLand)
            Toggle(isOn: $model.settings.showsGrid) {
                Text("Grid", bundle: .module)
            }
            TextField(text: $model.settings.name) {
                Text("Name", bundle: .module)
            }
        }
    }
}

/// Presents "New Landscape from Generator…": the questions with their preview, then the new map opens, or an alert tells
/// that it could not be saved.
struct MapLandscapePresentationModifier: ViewModifier {
    let model: MapLandscapeModel
    /// Opens the new map; `nil` routes to it in the Map list.
    var open: (@MainActor (UUID) -> Void)?

    @Environment(\.routeActions) private var routeActions

    func body(content: Content) -> some View {
        content
            .sizedSheet(isPresented: isAsking, idealSize: .pickerSheet) {
                MapLandscapeView(model: model)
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
