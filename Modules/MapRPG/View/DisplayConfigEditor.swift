// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

struct DisplayConfigEditor: View {
    let model: MapModel
    
    @Environment(MapRootModel.self) private var root
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    @State private var color = Color.black
    @State private var borderToggleEditModel: EditIdentifierModel<Bool> = EditIdentifierModel(value: false)
    @State private var tileImage: AKImage?
    
    var body: some View {
        Section {
#if !os(tvOS)
            CoverColorView(model: model, color: $color, saveAction: saveColor, resetAction: resetColor)

            TileCoordinatesView(model: model, tileImage: tileImage, clearTileCoordinatesAction: clearTileCoordinates)

            FlashlightModeView(model: model)

            ActivateBorderView(model: model, borderToggleEditModel: borderToggleEditModel, updateToggleValueAction: updateToggleValue)

            DisplayConfigBorderEditor(model: model)
                .opacity(model.displayConfig.hasBorder ? 1 : 0)
                .frame(maxHeight: model.displayConfig.hasBorder ? .infinity : 1)
                .allowsHitTesting(model.displayConfig.hasBorder)
                .accessibilityHidden(!model.displayConfig.hasBorder)
#endif
        } header: {
            Text("Config", bundle: .module)
        }
        .animation(reduceMotion ? nil : .default, value: model.displayConfig.hasBorder)
        .onChange(of: model.id, initial: true) {
#if !os(tvOS)
            resetColor()
            updateToggleValue()
#endif
        }
        // Structured: a slow result for the previous map or tile is cancelled, never assigned.
        // See CODE_AUDIT_26 §5.24.
        .task(id: TilePreviewKey(mapId: model.id, photoId: model.photoId, coordinates: model.displayConfig.tileCoordinates)) {
            await loadTileImage()
        }
    }
    
    private func resetColor() {
        guard color != model.displayConfig.color else { return }
        color <=> model.displayConfig.color
    }
    
    private func saveColor() {
        root.editController.reset(coverColor: color, itemId: model.id)
    }
    
    private func updateToggleValue() {
        let toggleValue = model.displayConfig.hasBorder
        if model.id != borderToggleEditModel.valueId || toggleValue != borderToggleEditModel.value {
            let editController = root.editController
            borderToggleEditModel.reset(valueId: model.id, value: toggleValue) { itemId, value in
                editController.reset(hasBorder: value, itemId: itemId)
            }
        }
    }
    
    // MARK: - Tile Coordinates

    private func clearTileCoordinates() {
        root.editController.reset(tileCoordinates: [], itemId: model.id)
        tileImage = nil
    }
    
    private func loadTileImage() async {
        guard let photoId = model.photoId,
              let tileRect = DisplayConfigTilePlan.tileRect(coordinates: model.displayConfig.tileCoordinates) else {
            tileImage = nil
            return
        }
        let mapId = model.id
        // The library photo, as the editor shows it (not the running game's copy).
        guard let (fullImage, degrees) = await root.photoRoot.fetchPhotoImage(for: photoId, useGame: false),
              !Task.isCancelled, mapId == model.id else { return }
        tileImage = MapTileImage.crop(fullImage, degrees: degrees, to: tileRect)
    }
}

/// What the cover-tile preview depends on; `.task(id:)` restarts when it changes.
private struct TilePreviewKey: Hashable {
    let mapId: UUID
    let photoId: UUID?
    let coordinates: [CGPoint]
}

#if !os(tvOS)
private struct CoverColorView: View {
    let model: MapModel
    @Binding var color: Color
    let saveAction: () -> Void
    let resetAction: () -> Void

    @Environment(MapRootModel.self) private var root

    var body: some View {
        LabeledContent {
            ColorPicker(selection: $color, supportsOpacity: false) {
                Text("Cover color", bundle: .module)
            }
            .labelsHidden()
            .moduleTint(root.configurable.module)
        } label: {
            Text("Cover color", bundle: .module)
        }
        .onChange(of: color) {
            saveAction()
        }
        .onChange(of: model.displayConfig.color) {
            resetAction()
        }
    }
}
#endif

/// The flashlight mode of the map: the players see only what their pins' lights reach.
private struct FlashlightModeView: View {
    let model: MapModel

    @Environment(MapRootModel.self) private var root

    var body: some View {
        Toggle(isOn: Binding(get: { model.isFlashlightOn }, set: { root.editController.reset(isFlashlightOn: $0, itemId: model.id) })) {
            Label {
                Text("Flashlight Mode", bundle: .module)
                Text("Players see only what the lights of their pins reach.", bundle: .module)
            } icon: {
                Image(systemName: "flashlight.on.fill")
            }
        }
    }
}

private struct ActivateBorderView: View {
    let model: MapModel
    let borderToggleEditModel: EditIdentifierModel<Bool>
    let updateToggleValueAction: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ToggleEditor(model: borderToggleEditModel, title: "Activate Border", bundle: .module, icon: "rectangle")
            .onChange(of: model.displayConfig.hasBorder) {
                withAnimation(reduceMotion ? nil : .default) { updateToggleValueAction() }
            }
    }
}

private struct TileCoordinatesView: View {
    let model: MapModel
    let tileImage: AKImage?
    let clearTileCoordinatesAction: () -> Void

    @Environment(MapRootModel.self) private var root
    @Environment(\.navigator) private var navigator
    @Environment(ScenesManager.self) private var scenesManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent {
                if let tileImage {
                    Image(akImage: tileImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 120, maxHeight: 80)
                        .background(Color.secondary.opacity(0.1))
                        .clipShape(.rect(cornerRadius: 8))
                        .accessibilityLabel(Text("Cover tile", bundle: .module))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                        )
                        .overlay(alignment: .topTrailing) {
                            Button(role: .destructive) {
                                withAnimation(reduceMotion ? nil : .default) {
                                    clearTileCoordinatesAction()
                                }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .imageScale(.large)
                                    .foregroundStyle(.white, .red, .red)
                            }
                            .accessibilityLabel(Text("Remove Tile", bundle: .module))
                            .frame(minWidth: 44, minHeight: 44)
                            .borderLessTVButtonStyle()
                            .padding(4)
                            .contentShape(.circle)
#if !os(visionOS)
                            .glassEffect(.regular.interactive())
#endif
                            .opacity(model.displayConfig.tileCoordinates.isEmpty ? 0.0 : 1.0)
                            .allowsHitTesting(!model.displayConfig.tileCoordinates.isEmpty)
                            .accessibilityHidden(model.displayConfig.tileCoordinates.isEmpty)
                        }
                }
                Spacer()

                Button {
                    // The cover tile is a type of the map editor: it opens there, drawing that type.
                    root.requestedDrawingType = .cover
                    MapEditorKind.map.open(model: model, root: root, navigator: navigator, scenesManager: scenesManager)
                } label: {
                    Label {
                        Text("Edit cover tile", bundle: .module)
                    } icon: {
                        Image(systemName: "rectangle.dashed")
                    }
                }
                .buttonStyle(.borderless)
                .moduleTint(root.configurable.module)
                .disabled(!MapEditorKind.map.isAvailable(for: model))

            } label: {
                Text("Cover tile", bundle: .module)
            }
        }
    }
}

#Preview(traits: .mockData) { DisplayConfigEditor(model: .preview).environment(ScenesManager()) }
