// @copyright André Trettin

import CoreRPG
import SwiftUI

struct RootGameMapViewer: View {
    init(
        root: MapRootModel,
        itemId: UUID,
        mode: MapDisplayMode,
        playerPinId: UUID?,
        registersGameToolbarSession: Bool = true,
        trailingViewportReservation: CGFloat = 0,
        bottomViewportReservation: CGFloat = 0,
        image: AKImage,
        video: PhotoVideoSource? = nil,
        degrees: Double,
        coMaster: MapCoMasterActions? = nil
    ) {
        self.root = root
        self.itemId = itemId
        self.mode = mode
        self.playerPinId = playerPinId
        self.registersGameToolbarSession = registersGameToolbarSession
        self.trailingViewportReservation = trailingViewportReservation
        self.bottomViewportReservation = bottomViewportReservation
        self.image = image
        self.video = video
        self.degrees = degrees
        self.coMaster = coMaster
    }

    let root: MapRootModel
    let itemId: UUID
    let mode: MapDisplayMode
    let playerPinId: UUID?
    let registersGameToolbarSession: Bool
    let trailingViewportReservation: CGFloat
    let bottomViewportReservation: CGFloat
    let image: AKImage
    let video: PhotoVideoSource?
    let degrees: Double
    /// Set in a Co-Master game: the host's screen shows the players' view and its door and room taps follow the story.
    let coMaster: MapCoMasterActions?

    @Environment(\.networkActions) private var networkActions

    var body: some View {
        MapEditor(
            editController: root.editController,
            image: image,
            video: video,
            photoDegrees: degrees,
            map: mapModel,
            trailingViewportReservation: trailingViewportReservation,
            bottomViewportReservation: bottomViewportReservation,
            configuration: MapEditorConfiguration(
                mode: mode == .player ? .player : .gameMaster,
                displayMode: mode == .player || coMaster != nil ? .player : .master,
                playerPinId: playerPinId,
                registersGameToolbarSession: registersGameToolbarSession
            ),
            actions: MapEditorActions(
                sendMapUpdates: sendMapUpdates,
                sendPinUpdate: sendPinUpdate,
                focused: focused,
                coMaster: coMaster,
                switchLight: switchLight
            )
        )
        .id(itemId)
    }

    private var mapModel: MapModel {
        root.gameController.gameItem(for: itemId)
    }

    private func sendMapUpdates() {
        if mode == .master {
            // A structural edit made in the 3D table while sharing was paused was never sent;
            // resuming here must push that content update before the map state.
            // See CODE_AUDIT_19 §3.12.
            if root.rootModel.mapsWithUnsharedStructure.remove(itemId) != nil {
                let root = root
                let itemId = itemId
                let networkActions = networkActions
                // Chained behind any earlier content update (2D, 3D or reshare), so the map
                // state a pin edit right after resuming sends cannot overtake it.
                root.rootModel.enqueueMapContentSend {
                    let content = await root.mapGameControllable.networkMapContentUpdate(for: itemId)
                    networkActions?.game(content, .generic, nil)
                    Self.sendMasterMapState(root: root, itemId: itemId, networkActions: networkActions)
                }
            } else {
                Self.sendMasterMapState(root: root, itemId: itemId, networkActions: networkActions)
            }
        } else if mapModel.pointer.isShown {
            networkActions?.game(root.gameController.networkPin(itemId: itemId, position: mapModel.pointer), .mapPin, nil)
        } else if let pin = mapModel.mapPins.first(where: { $0.id == playerPinId }) {
            networkActions?.game(root.gameController.networkPin(itemId: itemId, position: pin), .mapPin, nil)
        }
    }

    private static func sendMasterMapState(root: MapRootModel, itemId: UUID, networkActions: NetworkActions?) {
        _ = root.mapGameControllable.synchronizeBattleDefenders(itemId: itemId, isGameMaster: true)
        networkActions?.game(root.gameController.networkMapUpdate(for: itemId), .mapState, nil)
        if root.mapGameControllable.battleRoundModel.isRunning,
           let battleUpdate = root.mapGameControllable.networkBattleRoundUpdate(for: itemId) {
            networkActions?.game(battleUpdate, .battleRound, nil)
        }
    }

    private func sendPinUpdate(_ pinId: UUID) {
        guard mode == .player,
              let update = root.gameController.networkPin(itemId: itemId, pinId: pinId) else { return }
        networkActions?.game(update, .mapPin, nil)
    }

    /// The game master decides: the light changes here when the map state comes back.
    private func switchLight(_ entryId: UUID) {
        guard mode == .player, let playerPinId,
              let request = root.gameController.networkLightSwitch(itemId: itemId, entryId: entryId, pinId: playerPinId) else { return }
        // From a player, `.mapState` is a request to switch a light; see `MasterController+MapMessages.swift`.
        networkActions?.game(request, .mapState, nil)
    }

    private func focused() {
        guard mode == .master else { return }
        networkActions?.game(root.gameController.networkMapUpdate(for: itemId), .mapState, nil)
    }
}

#if !os(macOS)
#Preview(traits: .mockData) {
    RootGameMapViewer(
        root: .previewFixture(),
        itemId: MapModel.previewId,
        mode: .master,
        playerPinId: nil,
        registersGameToolbarSession: true,
        image: AKImage(systemName: "photo") ?? AKImage(),
        degrees: 0
    )
    .environment(DropPinModel())
}
#endif
