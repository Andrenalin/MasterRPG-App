// @copyright André Trettin

import CoreRPG
import SwiftUI
import CharacterRPG

/// Shared by the 2D map canvas (`MapEditorSession`) and GameRPG's 3D table
/// (`GameTableModel`, via `GameToolBarSession`) — the exact same toolbar,
/// buttons, and button actions render for both, so the game master sees one
/// consistent set of controls regardless of which representation is on screen.
struct GameToolBar<Session: GameToolBarSession, Header: View>: View {
    let model: Session
    let isMaster: Bool
    /// A row above the buttons and below the scale controls, aligned with the buttons on the
    /// leading edge (the iPhone's 2D / 3D switch). In compact width the display mode, "Share Map"
    /// and "Clear Map" buttons follow it, as one row would be too long for an iPhone.
    let header: Header

    init(
        model: Session,
        isMaster: Bool,
        @ViewBuilder header: () -> Header
    ) {
        self.model = model
        self.isMaster = isMaster
        self.header = header()
    }

    @Environment(AppWindowSizeModel.self) private var appWindowSizeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showToolBar: Bool = true
    @State private var hideScales: Bool = true

    var body: some View {
        GlassEffectContainerAll {
            VStack(alignment: .leading, spacing: 8) {
            if appWindowSizeModel.mode == .compact {
                VStack(spacing: 8) {
                    GameToolBarPinScaleView(model: model)
                        .padding(.horizontal)

                    HStack(spacing: 8) {
                        GameToolBarReshareButtonView(model: model)
                        GameToolBarHexMapScaleView(model: model)
                    }
                    .padding([.horizontal, .bottom])
                }
                .offset(x: hideScales || !showToolBar ? -500 : 0)
                .allowsHitTesting(!hideScales && showToolBar)
                .accessibilityHidden(hideScales || !showToolBar)
                .animation(reduceMotion ? nil : .bouncy, value: hideScales)
            } else {
#if os(macOS)
                Divider()
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
#endif
            }

        if appWindowSizeModel.mode == .compact {
            HStack {
                header

                if isMaster && showToolBar {
                    HStack {
                        GameToolBarDisplayModeButton(model: model)
                        GameToolBarShareMapButton(model: model)
                        GameToolBarClearMapButton(model: model)
                    }
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
        } else {
            header
        }

        HStack {
#if !os(visionOS)
            // On visionOS the toolbar sits in a panel the seat's map button opens and closes,
            // so it has no collapse button of its own.
            if isMaster {
                Button {
                    withAnimation(reduceMotion ? nil : .default) { showToolBar.toggle() }
                } label: {
                    Image(systemName: showToolBar ? "arrow.left.square.fill" : "arrow.right.square")
                        .contentTransition(.symbolEffect(.replace.downUp))
                        .roundButtonIconFrame()
                }
                .selectedRoundButton(
                    title: String(localized: toggleToolBarTitle),
                    module: .map,
                    isSelected: showToolBar
                )
            }
#endif
            HStack {
                if showToolBar {
                    HStack {
                        if isMaster {
#if os(macOS) || os(visionOS)
                            GameToolBarBattleRoundButtonView()
#endif
                            if appWindowSizeModel.mode == .regular {
                                GameToolBarDisplayModeButton(model: model)
                                GameToolBarShareMapButton(model: model)
                            }

                            GameToolBarBarButtonsView(model: model)

                            if appWindowSizeModel.mode == .regular {
                                GameToolBarClearMapButton(model: model)
                            }

                            if appWindowSizeModel.mode == .regular {
                                GameToolBarHideScaleButtonView(hideScales: $hideScales)

                                if !hideScales {
                                    HStack(spacing: 8) {
                                        GameToolBarReshareButtonView(model: model)
                                        GameToolBarHexMapScaleView(model: model)
                                    }
                                    GameToolBarPinScaleView(model: model)
                                }
                            }
                            Spacer()
                            if appWindowSizeModel.mode == .compact {
                                GameToolBarHideScaleButtonView(hideScales: $hideScales)
                            }
                        }
                    }
                }
            }
            .applyIf(!showToolBar) {
                $0.frame(width: 0)
            }
            .offset(x: showToolBar ? 0 : -250)
        }
        }
        .padding(.horizontal)
        .animation(
            reduceMotion ? nil : .bouncy.delay(hideScales ? 0 : 0.25),
            value: showToolBar
        )
        }
    }

    private var toggleToolBarTitle: LocalizedStringResource {
        showToolBar
            ? LocalizedStringResource("Hide Toolbar", bundle: .module)
            : LocalizedStringResource("Show Toolbar", bundle: .module)
    }
}

extension GameToolBar where Header == EmptyView {
    init(model: Session, isMaster: Bool) {
        self.init(model: model, isMaster: isMaster) {
            EmptyView()
        }
    }
}

// MARK: - Extracted subviews (CODE_AUDIT §8.3)
//
// Each gives SwiftUI its own diffing boundary, instead of the previous computed
// `some View` properties on `GameToolBar` itself that all re-evaluated whenever any part
// of `GameToolBar`'s body did.

private struct GameToolBarDisplayModeButton<Session: GameToolBarSession>: View {
    let model: Session

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) {
                model.displayMode = model.displayMode.toggled()
            }
        } label: {
            Image(systemName: model.displayMode.toolBarIcon)
                .contentTransition(.symbolEffect(.replace.byLayer))
                .roundButtonIconFrame()
                .accessibilityValue(accessibilityValue)
        }
        .selectedRoundButton(
            title: String(localized: "Display Mode", bundle: .module),
            module: .map,
            isSelected: model.displayMode != .master
        )
    }

    private var accessibilityValue: Text {
        switch model.displayMode {
        case .master:
            Text("Master", bundle: .module)
        case .player:
            Text("Player", bundle: .module)
        case .reader:
            Text("Reader", bundle: .module)
        }
    }
}

private struct GameToolBarShareMapButton<Session: GameToolBarSession>: View {
    let model: Session

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) {
                model.isStreaming.toggle()
            }
            if model.isStreaming {
                model.sendMapUpdates()
            }
        } label: {
            let symbolName = "antenna.radiowaves.left.and.right\(model.isStreaming ? "" : ".slash")"
            Image(systemName: symbolName)
                .contentTransition(.symbolEffect(.replace.wholeSymbol))
                .roundButtonIconFrame()
                .accessibilityValue(
                    model.isStreaming
                        ? Text("Enabled", bundle: .module)
                        : Text("Disabled", bundle: .module)
                )
        }
        .selectedRoundButton(
            title: String(localized: "Share Map", bundle: .module),
            module: .map,
            isSelected: model.isStreaming
        )
    }
}

private struct GameToolBarClearMapButton<Session: GameToolBarSession>: View {
    let model: Session

    @Environment(\.networkActions) private var networkActions

    var body: some View {
        Button {
            // Like every other edit, it reaches the players only while sharing is on; the game
            // master's own screen is always cleared.
            networkActions?.clearMap(model.isStreaming)
        } label: {
            Image(systemName: "xmark.rectangle")
                .roundButtonIconFrame()
        }
        .selectedRoundButton(
            title: String(localized: "Clear Map", bundle: .module),
            module: .map,
            isSelected: false
        )
    }
}

private struct GameToolBarBarButtonsView<Session: GameToolBarSession>: View {
    let model: Session

    @Environment(MapRootModel.self) private var root
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    var body: some View {
        ChooseMapPinsButton(root: root, focusedRoomId: model.focusedRoomId) {
            if model.isStreaming { model.sendMapUpdates() }
        }

        Button {
            togglePointingMode()
        } label: {
            let symbolName = "hand.point.up.left\(model.isPointing ? ".fill" : "")"
            Image(systemName: symbolName)
                .contentTransition(.symbolEffect(.replace.offUp))
                .roundButtonIconFrame()
                .accessibilityValue(
                    model.isPointing
                        ? Text("Enabled", bundle: .module)
                        : Text("Disabled", bundle: .module)
                )
        }
        .selectedRoundButton(
            title: String(localized: "Pointing Mode", bundle: .module),
            module: .map,
            isSelected: model.isPointing
        )

        GameToolBarFlashlightButton(model: model)

        GameToolBarPartyPinButton(model: model)
    }

    /// Turning the shared pointer on reveals and centers it — folding in what
    /// used to be the 3D table's separate "Center Pointer" button; turning it
    /// off hides it. One action for both renderers: it only mutates the map's
    /// pointer pin through `root`, nothing view-specific.
    private func togglePointingMode() {
        guard let mapId = model.currentMapId else { return }
        withAnimation(reduceMotion ? nil : .default) {
            if model.isPointing {
                guard root.gameController.togglePointer(itemId: mapId) else { return }
            } else {
                guard root.gameController.showPointerAtMapCenter(itemId: mapId) else { return }
            }
            model.isPointing.toggle()
        }
        if model.isStreaming { model.sendMapUpdates() }
    }
}

/// Switches the flashlight mode of the shown map.
private struct GameToolBarFlashlightButton<Session: GameToolBarSession>: View {
    let model: Session

    @Environment(MapRootModel.self) private var root

    private var isOn: Bool {
        model.currentMapId.map { root.gameController.liveMap(for: $0).isFlashlightOn } ?? false
    }

    var body: some View {
        Button {
            toggle()
        } label: {
            Image(systemName: isOn ? "flashlight.on.fill" : "flashlight.off.fill")
                .roundButtonIconFrame()
                .accessibilityValue(isOn ? Text("Enabled", bundle: .module) : Text("Disabled", bundle: .module))
        }
        .selectedRoundButton(
            title: String(localized: "Flashlight Mode", bundle: .module),
            module: .map,
            isSelected: isOn
        )
        .disabled(model.currentMapId == nil)
    }

    private func toggle() {
        guard let mapId = model.currentMapId, root.gameController.toggleFlashlight(itemId: mapId) else { return }
        // The mode travels with the map's content, not with its live state.
        root.rootModel.mapsWithUnsharedStructure.insert(mapId)
        model.lightingChanged()
        if model.isStreaming { model.sendMapUpdates() }
    }
}

/// Groups the players' pins of the shown map to one party pin, or splits it into them again.
private struct GameToolBarPartyPinButton<Session: GameToolBarSession>: View {
    let model: Session

    @Environment(MapRootModel.self) private var root

    private var isOn: Bool {
        model.currentMapId.map { root.gameController.liveMap(for: $0).isPartyGrouped } ?? false
    }

    var body: some View {
        Button {
            toggle()
        } label: {
            Image(systemName: isOn ? "person.3.fill" : "person.3")
                .roundButtonIconFrame()
                .accessibilityValue(isOn ? Text("Enabled", bundle: .module) : Text("Disabled", bundle: .module))
        }
        .selectedRoundButton(
            title: String(localized: "Party Pin", bundle: .module),
            module: .map,
            isSelected: isOn
        )
        .disabled(model.currentMapId == nil)
    }

    private func toggle() {
        guard let mapId = model.currentMapId,
              root.gameController.setPartyGrouped(itemId: mapId, isGrouped: !isOn) else { return }
        // The choice travels with the map's content, the pins' spots with its live state.
        root.rootModel.mapsWithUnsharedStructure.insert(mapId)
        model.lightingChanged()
        if model.isStreaming { model.sendMapUpdates() }
    }
}

private struct GameToolBarPinScaleView<Session: GameToolBarSession>: View {
    let model: Session

    @ViewBuilder
    var body: some View {
        @Bindable var model = model
        HStack {
#if !os(tvOS)
            Text("Pin Scale", bundle: .module)

            Slider(value: $model.pinScale, in: MapEditorScaleRanges.pinScale) {
                Text("Pin Scale", bundle: .module)
            }
            .labelsHidden()
            .accessibilityValue(
                Double(model.pinScale).formatted(
                    FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
                )
            )
#endif
        }
    }
}

private struct GameToolBarHexMapScaleView<Session: GameToolBarSession>: View {
    let model: Session
    /// True while the scale slider is dragged: the grid is rebuilt when the drag ends.
    @State private var isEditingHexScale = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    var body: some View {
        @Bindable var model = model
        HStack {
#if !os(tvOS)
            Button {
                withAnimation(reduceMotion ? nil : .default) {
                    model.toggleHexMap()
                }
            } label: {
                let symbolName = model.isHexMap ? "hexagon.fill" : "hexagon"
                Image(systemName: symbolName)
                    .contentTransition(.symbolEffect(.replace.wholeSymbol))
                    .roundButtonIconFrame()
                    .accessibilityLabel(Text("Hex Grid", bundle: .module))
                    .accessibilityValue(
                        model.isHexMap
                            ? Text("Enabled", bundle: .module)
                            : Text("Disabled", bundle: .module)
                    )
            }
            .frame(minWidth: 44, minHeight: 44)
            .gameOverlayControlStyle(isSelected: model.isHexMap)

            Text("Hex Scale", bundle: .module)
                .foregroundStyle(.primary)

            Slider(value: $model.hexScale, in: MapEditorScaleRanges.hexScale) {
                Text("Hex Scale", bundle: .module)
            } onEditingChanged: { isEditing in
                isEditingHexScale = isEditing
                if !isEditing {
                    model.commitHexScale()
                }
            }
            // A change outside a drag (VoiceOver's adjust action, a key press) has no release.
            .onChange(of: model.hexScale) {
                if !isEditingHexScale {
                    model.commitHexScale()
                }
            }
            .labelsHidden()
            .accessibilityValue(model.hexScale.formatted(.number.precision(.fractionLength(0))))
#endif
        }
    }
}

#if os(macOS) || os(visionOS)
/// Opens / closes the Battle Round window (iOS keeps it in the game menu).
private struct GameToolBarBattleRoundButtonView: View {
    @Environment(ScenesManager.self) private var scenesManager

    var body: some View {
        let isPresented = scenesManager.getSceneState(for: .battleRound).isPresentedInGameMenu
        Button {
            if isPresented {
                scenesManager.dismissWindow(.battleRound)
            } else {
                scenesManager.openWindow(.battleRound)
            }
        } label: {
            Image(systemName: "shield.lefthalf.filled")
                .roundButtonIconFrame()
        }
        .selectedRoundButton(
            title: String(localized: "Battle Round", bundle: .module),
            module: .map,
            isSelected: isPresented
        )
    }
}
#endif

private struct GameToolBarHideScaleButtonView: View {
    @Binding var hideScales: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .default) { hideScales.toggle() }
        } label: {
            let symbolName = "square.arrowtriangle.4.outward"
            Image(systemName: symbolName)
                .roundButtonIconFrame()
        }
        .selectedRoundButton(
            title: String(localized: "Toggle Scale Controls", bundle: .module),
            module: .map,
            isSelected: !hideScales
        )
    }
}

private struct GameToolBarReshareButtonView<Session: GameToolBarSession>: View {
    let model: Session

    @Environment(MapRootModel.self) private var root
    @Environment(\.networkActions) private var networkActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    var body: some View {
        Button {
            guard let mapId = model.currentMapId else { return }
            let root = root
            let networkActions = networkActions
            // The content update carries the structure: the map is shared now. Left marked, the
            // next room edit sent the content again. See CODE_AUDIT_31 §5.49.
            root.rootModel.mapsWithUnsharedStructure.remove(mapId)
            root.rootModel.enqueueMapContentSend {
                let update = await root.gameController.networkMapContentUpdate(for: mapId)
                networkActions?.game(update, .generic, nil)
            }
            withAnimation(reduceMotion ? nil : .default) {
                model.resetReshare()
            }
        } label: {
            let symbolName = "square.and.arrow.up"
            Image(systemName: symbolName)
                .roundButtonIconFrame()
        }
        .disabled(!model.canReshare)
        .opacity(model.canReshare ? 1 : 0)
        .allowsHitTesting(model.canReshare)
        .accessibilityHidden(!model.canReshare)
        .selectedRoundButton(
            title: String(localized: "Refresh Shared Map", bundle: .module),
            module: .map,
            isSelected: false
        )
    }
}

#Preview {
    @Previewable var editorModel = MapEditorSession(
        map: .empty,
        image: AKImage(),
        photoDegrees: 0,
        containerSize: CGSize(width: 400, height: 600),
        mapMode: .gameMaster
    )
    HStack {
        GameToolBar(model: editorModel, isMaster: true)
            .environment(MapRootModel.preview)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
}
