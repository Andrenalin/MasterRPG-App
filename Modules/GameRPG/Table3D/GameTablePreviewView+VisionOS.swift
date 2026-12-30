// @copyright André Trettin

#if os(visionOS)
import CoreRPG
import MapRPG
import RealityKit
import SwiftUI

/// The map editor's 3D preview on visionOS: a volume that shows the map the way the game master
/// sees it on the table, with the map's rooms and pins.
///
/// It is the table without the game: no seats, no dice, no TabletopKit session and no SharePlay.
/// The game master shows and hides rooms, opens doors and moves pins on it as at a game, and the
/// editor next to the window takes each of those as its own edit (`MapTablePreviewLink`); what
/// is edited in 2D shows in the volume. The model it builds registers nowhere and never reads
/// the game's map or writes to it. The editor hands over its link (`MapTablePreviewModel`); the
/// window closes itself when the editor takes it back.
public struct GameTablePreviewView: View {
    let root: GameRoot

    @Environment(\.dismissWindow) private var dismissWindow

    public init(root: GameRoot) {
        self.root = root
    }

    public var body: some View {
        let preview = root.mapRoot.tablePreview
        Group {
            if let link = preview.link {
                // Each time the window is asked for builds a new table: moving one model's
                // entities into the next scene is what left the flat table black (see
                // `GameTableView` on iOS).
                GameTablePreviewVolume(root: root, link: link)
                    .id(preview.revision)
            }
        }
        .onChange(of: preview.link == nil) { _, hasNoLink in
            guard hasNoLink else { return }
            dismissWindow(id: SceneId.mapTablePreview.rawValue)
        }
    }
}

private struct GameTablePreviewVolume: View {
    let root: GameRoot
    let link: MapTablePreviewLink

    @State private var game: GameTableModel?
    /// Tracks the in-flight room toggle/focus request so a rapid second tap cancels the first
    /// instead of both racing the fog recomposite.
    @State private var roomActionCoordinator = RoomActionCoordinator()
    /// Lowers the near walls on every frame, as at a game.
    @State private var cutawaySubscription: EventSubscription?

    var body: some View {
        GeometryReader3D { proxy in
            if let game {
                RealityView { content, attachments in
                    content.add(game.renderer.root)
                    placeTable(of: game, in: content, proxy: proxy)
                    if let menu = attachments.entity(for: TablePopoverKind.pinMenu.attachmentId) {
                        game.registerAttachment(menu, for: .pinMenu)
                    }
                    // The viewer is taken to stand in front of the volume; see `GameTableView`.
                    let board = game.setup.board
                    cutawaySubscription = content.subscribe(to: SceneEvents.Update.self) { _ in
                        let viewer = board.structureSpace.convert(position: SIMD3<Float>(0, 1, 2), from: nil)
                        board.updateCutaway(cameraInStructureSpace: viewer)
                    }
                } update: { content, attachments in
                    // Keeps the table on the floor of the volume when the person resizes it.
                    placeTable(of: game, in: content, proxy: proxy)
                    game.updateAttachmentPositions()
                    for callout in game.callouts {
                        if let label = attachments.entity(for: GameTableCalloutAttachment.attachmentId(for: callout.id)) {
                            game.registerCallout(label, for: callout.id)
                        }
                    }
                    game.updateCalloutAnchors()
                } attachments: {
                    ForEach(game.callouts) { callout in
                        Attachment(id: GameTableCalloutAttachment.attachmentId(for: callout.id)) {
                            GameTableCalloutAttachment(game: game, callout: callout)
                        }
                    }
                    Attachment(id: TablePopoverKind.pinMenu.attachmentId) {
                        GamePinActionMenu(game: game)
                    }
                }
                // The same touches as at a game; the model hands each one to the editor.
                .simultaneousGesture(pinDragGesture(of: game))
                .simultaneousGesture(
                    TapGesture()
                        .targetedToEntity(where: .has(DoorComponent.self))
                        .onEnded { value in
                            guard let doorId = value.entity.components[DoorComponent.self]?.doorId else { return }
                            roomActionCoordinator.perform { await game.toggleDoor(doorId) }
                        }
                )
                .simultaneousGesture(
                    TapGesture()
                        .targetedToEntity(where: .has(LightSwitchComponent.self))
                        .onEnded { value in
                            guard let entryId = value.entity.components[LightSwitchComponent.self]?.entryId else { return }
                            roomActionCoordinator.perform { await game.lightTapped(entryId) }
                        }
                )
                .simultaneousGesture(pinTapGesture(of: game))
                .simultaneousGesture(roomDoubleTapGesture(of: game))
                .simultaneousGesture(roomLongPressGesture(of: game))
            }
        }
        .task {
            await loadGame()
        }
        // Whatever the editor changes (in 2D, or by undo) is drawn in the volume.
        .task(id: link.revision) {
            await game?.previewRevisionChanged()
        }
        .onChange(of: link.displayMode) { _, newValue in
            game?.displayMode = newValue
        }
        .onDisappear {
            roomActionCoordinator.cancel()
            // The pin menu's attachment does not outlive the window; see `TablePopoverAnchor.register(_:in:)`.
            game?.detachAttachments()
            game?.detachCallouts()
        }
    }

    private func pinDragGesture(of game: GameTableModel) -> some Gesture {
        DragGesture(minimumDistance: 5)
            .targetedToEntity(where: .has(PinComponent.self))
            .onChanged { value in
                withPinDragTarget(value) { parent in
                    value.convert(value.location3D, from: .local, to: parent)
                } perform: { pinId, position in
                    game.pinDragChanged(pinId: pinId, position: position)
                }
            }
            .onEnded { value in
                withPinDragTarget(value) { parent in
                    value.convert(value.location3D, from: .local, to: parent)
                } perform: { pinId, position in
                    game.pinDragEnded(pinId: pinId, position: position)
                }
            }
    }

    /// Double tap and tap on a pin. A tap hits one entity, so a pin standing over a room's fog
    /// keeps it from the room.
    private func pinTapGesture(of game: GameTableModel) -> some Gesture {
        TapGesture(count: 2)
            .targetedToEntity(where: .has(PinComponent.self))
            .exclusively(
                before: TapGesture()
                    .targetedToEntity(where: .has(PinComponent.self))
            )
            .onEnded { value in
                switch value {
                case .first(let doubleTap):
                    guard let pinId = doubleTap.entity.components[PinComponent.self]?.pinId else { return }
                    game.pinDoubleTapped(pinId: pinId)
                case .second(let tap):
                    guard let pinId = tap.entity.components[PinComponent.self]?.pinId else { return }
                    game.pinTapped(pinId: pinId)
                }
            }
    }

    private func roomDoubleTapGesture(of game: GameTableModel) -> some Gesture {
        TapGesture(count: 2)
            .targetedToEntity(where: .has(RoomComponent.self))
            .onEnded { value in
                guard let roomId = value.entity.components[RoomComponent.self]?.roomId else { return }
                roomActionCoordinator.perform { await game.toggleRoomVisibility(roomId) }
            }
    }

    private func roomLongPressGesture(of game: GameTableModel) -> some Gesture {
        LongPressGesture(minimumDuration: 0.45, maximumDistance: 5)
            .targetedToEntity(where: .has(RoomComponent.self))
            .onEnded { value in
                guard let roomId = value.entity.components[RoomComponent.self]?.roomId else { return }
                roomActionCoordinator.perform { await game.toggleRoomFocus(roomId) }
            }
    }

    private func placeTable(of game: GameTableModel, in content: RealityViewContent, proxy: GeometryProxy3D) {
        let volumeBounds = content.convert(proxy.frame(in: .local), from: .local, to: .scene)
        game.renderer.placeTable(bottomY: volumeBounds.min.y)
    }

    private func loadGame() async {
        let model = GameTableModel(mapRoot: root.mapRoot, photoRoot: root.photoRoot)
        // Before anything else, so that nothing of the model reads or writes the game's map.
        model.previewLink = link
        await model.renderer.loadAssets()
        guard !Task.isCancelled else { return }

        // Seen as the game master sees the map, with the editor's display mode as lens.
        model.isGameMaster = true
        model.displayMode = link.displayMode
        model.drawnPreviewRevision = link.revision
        game = model

        await model.handleMapChange(isGameMaster: true)
        guard !Task.isCancelled else { return }
        model.resetReshare()
        model.syncPawnsWithMapPins()
    }
}

#endif
