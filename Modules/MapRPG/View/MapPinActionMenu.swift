// @copyright André Trettin

import CharacterRPG
import CoreRPG
import PhotoRPG
import SwiftUI

// Pin action menu in the style of the game master's side menu
// (`MasterModuleWindowMenu`): circular buttons in a `MapPopover` panel
// pointing at the pin, on every platform. The actions are the same as
// `MapPinActionContext.actions`.

/// A row of pin action buttons, in two rows where the screen is too narrow for one.
struct MapPinActionMenuStack: View {
    let model: MapPinNode
    let context: MapPinActionContext

    @Environment(MapRootModel.self) private var root
    @Namespace private var photoSpace

    /// The context's actions; "Add Pin to Battle Round" only while a battle runs on this map and
    /// the pin has no turn yet.
    private var actions: [MapPinButtonType] {
        let battleRound = root.mapGameControllable.battleRoundModel
        let canJoinBattle = battleRound.canJoinBattle(
            pinId: model.pin.id,
            on: root.gameController.gameModel.currentItemId
        )
        // Only the party's sight counts for what is shown.
        return context.actions.filter { ($0 != .battle || canJoinBattle) && ($0 != .sight || model.pin.isPlayer) }
    }

    var body: some View {
        // No glass container: the panel is glass already and the buttons are flat (no glass inside
        // glass), so a container around them had no glass children and did nothing.
        // See CODE_AUDIT_21 §8.4.
        MapPinActionRows {
            ForEach(actions, id: \.self) { type in
                MapPinActionMenuButton(pin: model.pin, type: type) {
                    model.perform(type, context: context)
                } choose: { setting in
                    model.choose(setting, context: context)
                }
                .applyIf(type == .photo || type == .character) {
                    $0.matchedTransitionSource(id: type.label, in: photoSpace)
                }
            }
        }
        .modifier(
            MapPinPhotoSelectionModifier(
                model: model,
                context: context,
                photoSpace: photoSpace
            )
        )
        .modifier(
            MapPinCharacterSelectionModifier(
                model: model,
                context: context,
                characterSpace: photoSpace
            )
        )
    }
}

/// The game master's pin actions for a map surface without a `MapPinNode`: GameRPG's 3D
/// table, which performs the actions itself.
struct MapPinGameActionMenu: View {
    let pin: MapPinModel
    let actions: [MapPinButtonType]
    let perform: @MainActor (MapPinButtonType) -> Void
    let choose: @MainActor (MapPinSetting) -> Void

    var body: some View {
        MapPinActionRows {
            ForEach(actions.filter { $0 != .sight || pin.isPlayer }, id: \.self) { type in
                MapPinActionMenuButton(pin: pin, type: type) {
                    perform(type)
                } choose: { setting in
                    choose(setting)
                }
            }
        }
    }
}

/// The pin's action buttons side by side inside their popover panel.
private struct MapPinActionRows<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.mapPopoverMaxWidth) private var maxWidth

    var body: some View {
        MapPopoverRowsLayout(
            maxWidth: maxWidth - 2 * MapPopoverLayout.contentInset,
            spacing: MapPopoverLayout.actionSpacing
        ) {
            content
        }
        .padding(MapPopoverLayout.contentInset)
    }
}

/// One button of the pin's popover. Size, light and sight open a menu of their values, with the pin's current one checked.
struct MapPinActionMenuButton: View {
    let pin: MapPinModel
    let type: MapPinButtonType
    let action: () -> Void
    let choose: (MapPinSetting) -> Void

    var body: some View {
        Group {
            switch type {
            case .resize, .light, .sight:
                MapPopoverMenuButton(
                    title: Text(type.localizedLabel(for: pin)),
                    systemImage: type.systemImage(for: pin),
                    tint: type.tint(for: pin)
                ) {
                    MapPinSettingPicker(pin: pin, type: type, choose: choose)
                }
            case .remove, .copy, .photo, .character, .dead, .visibility, .highlight, .battle:
                MapPopoverButton(
                    title: Text(type.localizedLabel(for: pin)),
                    systemImage: type.systemImage(for: pin),
                    tint: type.tint(for: pin),
                    action: action
                )
            }
        }
        .disabled(!type.isEnabled(for: pin))
    }
}

/// The values of one of the pin's settings, in the menu of its button.
private struct MapPinSettingPicker: View {
    let pin: MapPinModel
    let type: MapPinButtonType
    let choose: (MapPinSetting) -> Void

    var body: some View {
        switch type {
        case .resize:
            Picker(selection: Binding(get: { pin.size }, set: { choose(.size($0)) })) {
                ForEach(MapPinModel.MapPinSize.allCases) { size in
                    Text(size.title).tag(size)
                }
            } label: {
                Text("Pin Size", bundle: .module)
            }
            .pickerStyle(.inline)
        case .light:
            Picker(selection: Binding(
                get: { MapPinLight.allCases.first { $0.meters == pin.lightMeters } },
                set: { if let light = $0 { choose(.light(light)) } }
            )) {
                ForEach(MapPinLight.allCases) { light in
                    Text(light.title).tag(Optional(light))
                }
            } label: {
                Text("Pin Light", bundle: .module)
            }
            .pickerStyle(.inline)
        case .sight:
            Picker(selection: Binding(get: { pin.sight }, set: { choose(.sight($0)) })) {
                ForEach(CharacterVision.allCases) { vision in
                    Text(vision.title).tag(vision)
                }
            } label: {
                Text("Pin Sight", bundle: .module)
            }
            .pickerStyle(.inline)
        case .remove, .copy, .photo, .character, .dead, .visibility, .highlight, .battle:
            EmptyView()
        }
    }
}

/// Presents the photo picker for the editor's "Choose Pin Photo" action and
/// writes the selection back into the pin.
struct MapPinPhotoSelectionModifier: ViewModifier {
    let model: MapPinNode
    let context: MapPinActionContext
    let photoSpace: Namespace.ID

    @Environment(MapRootModel.self) private var root
#if os(macOS)
    @Environment(ScenesManager.self) private var scenesManager
#endif

    @State private var selectedPhoto = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    func body(content: Content) -> some View {
        @Bindable var model = model

        content
#if os(macOS)
            .onChange(of: model.isPhotoSelectionPresented) { _, isPresented in
                guard context == .editor, isPresented else { return }
                root.photoRoot.itemSelectionModel = selectedPhoto
                scenesManager.openWindow(SceneId(rawValue: NetworkModules.photo.linkWindowId))
                model.isPhotoSelectionPresented = false
            }
            .onChange(of: selectedPhoto.selection) {
                guard context == .editor, let itemId = selectedPhoto.itemId else { return }
                withAnimation { model.replacePhoto(with: itemId) }
                selectedPhoto.resetSelection(itemId: nil, entryId: nil)
            }
#else
            .sheet(isPresented: context == .editor ? $model.isPhotoSelectionPresented : .constant(false)) {
                ManagedPresentationView {
                    root.viewController.photoSelection(root: root, selectionModel: selectedPhoto)
                        .navigationTransition(.zoom(sourceID: MapPinButtonType.photo.label, in: photoSpace))
                }
            }
            .onChange(of: model.isPhotoSelectionPresented) {
                guard context == .editor,
                      !model.isPhotoSelectionPresented,
                      !selectedPhoto.selection.isEmpty else { return }
                withAnimation { model.replacePhoto(with: selectedPhoto.itemId) }
                selectedPhoto.resetSelection(itemId: nil, entryId: nil)
            }
#endif
    }
}

/// Presents the character picker for the editor's "Choose Pin Character" action and
/// writes the selection back into the pin's `characterId`.
struct MapPinCharacterSelectionModifier: ViewModifier {
    let model: MapPinNode
    let context: MapPinActionContext
    let characterSpace: Namespace.ID

    @Environment(MapRootModel.self) private var root
#if os(macOS)
    @Environment(ScenesManager.self) private var scenesManager
#endif

    @State private var selectedCharacter = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    func body(content: Content) -> some View {
        @Bindable var model = model

        content
#if os(macOS)
            .onChange(of: model.isCharacterSelectionPresented) { _, isPresented in
                guard context == .editor, isPresented else { return }
                root.characterRoot.itemSelectionModel = selectedCharacter
                scenesManager.openWindow(SceneId(rawValue: NetworkModules.value.linkWindowId))
                model.isCharacterSelectionPresented = false
            }
            .onChange(of: selectedCharacter.selection) {
                guard context == .editor, let itemId = selectedCharacter.itemId else { return }
                withAnimation { model.replaceCharacter(with: itemId) }
                selectedCharacter.resetSelection(itemId: nil, entryId: nil)
            }
#else
            .sheet(isPresented: context == .editor ? $model.isCharacterSelectionPresented : .constant(false)) {
                ManagedPresentationView {
                    root.viewController.characterSelection(root: root, selectionModel: selectedCharacter)
                        .navigationTransition(.zoom(sourceID: MapPinButtonType.character.label, in: characterSpace))
                }
            }
            .onChange(of: model.isCharacterSelectionPresented) {
                guard context == .editor,
                      !model.isCharacterSelectionPresented,
                      !selectedCharacter.selection.isEmpty else { return }
                withAnimation { model.replaceCharacter(with: selectedCharacter.itemId) }
                selectedCharacter.resetSelection(itemId: nil, entryId: nil)
            }
#endif
    }
}

#Preview("Pin Action Menu", traits: .mockData) {
    @Previewable @State var model = MapPinViewModel(
        mapPins: [.empty(MapModel.previewId)],
        pointer: .empty
    )
    HStack(alignment: .top) {
        MapPinActionMenuStack(model: model.mapPinNodes[0], context: .editor)
        MapPinActionMenuStack(model: model.mapPinNodes[0], context: .gameMaster)
    }
    .background(Color.blue.gradient)
}

#Preview("Game Table Pin Actions") {
    let pin = MapPinModel.empty(MapModel.previewId)
    VStack {
        MapPinGameActionMenu(pin: pin, actions: MapPinActionContext.gameMaster.actions) { _ in } choose: { _ in }
        // As narrow as an iPhone in portrait.
        MapPinGameActionMenu(pin: pin, actions: MapPinActionContext.gameMaster.actions) { _ in } choose: { _ in }
            .environment(\.mapPopoverMaxWidth, 370)
    }
    .background(Color.blue.gradient)
}
