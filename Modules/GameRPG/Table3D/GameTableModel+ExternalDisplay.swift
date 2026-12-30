// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG

// The 3D table on an external display (a second screen, or a mirrored player window). It is a
// table of its own that shows what the players see (no hidden rooms, no fogged monsters) and
// that nobody operates: it never registers with the game (`GameRootModel.gameTableModel` is the
// game master's table), has no network actions and takes no gestures. The game master changes the
// map on the other table and through the network, and this model follows through what the map
// model says, because no controller refreshes it. A Solo Game's table follows the map the same
// way: the story changes it, not the table.

extension GameTableModel {
    /// Everything of the current map the table draws: when one of these changes, the table is
    /// drawn again. Read inside `Observations`, so reading a value here is what subscribes to it.
    struct ExternalDisplayState: Equatable, Sendable {
        var mapId: UUID?
        var board: Board?
        var pins: [MapPinModel]
        var pointer: MapPinModel?
        var healthPercents: [Double?]
        var activeAttackerPinId: UUID?

        /// What a change redraws the fog and structures for; a change of the pins alone only
        /// moves the pawns.
        struct Board: Equatable, Sendable {
            var photoId: UUID?
            var width: CGFloat
            var height: CGFloat
            /// The photo's version and rotation, which the board is rendered with.
            var photoVersion: Int?
            var photoDegrees: Double?
            var entries: [MapEntryModel]
            var displayConfig: DisplayConfigModel
            /// The flashlight mode and the ground seen in it.
            var flashlight: MapFlashlight?
        }
    }

    /// Wires a new table to the running game. The table of the game master, a player or a Solo Game's host is the game's
    /// table; the one on an external display only shows the players' view, whoever runs the game, and stays unknown to it.
    func joinGame(of root: GameRoot, isExternalDisplay: Bool) {
        if isExternalDisplay {
            isGameMaster = false
        } else {
            configureSession(from: root)
            root.gameModel.gameTableModel = self
        }
    }

    func externalDisplayState() -> ExternalDisplayState {
        let battleRound = mapRoot.mapGameControllable.battleRoundModel
        guard let mapModel = currentMapModel() else {
            return ExternalDisplayState(
                mapId: mapRoot.mapGameControllable.gameModel.currentItemId,
                board: nil,
                pins: [],
                pointer: nil,
                healthPercents: [],
                activeAttackerPinId: nil
            )
        }
        let pins = mapModel.mapPins
        let photo = mapModel.photoId.flatMap(photoMetadata(for:))
        return ExternalDisplayState(
            mapId: mapModel.id,
            board: .init(
                photoId: mapModel.photoId,
                width: mapModel.width,
                height: mapModel.height,
                photoVersion: photo?.version,
                photoDegrees: photo?.degrees,
                entries: mapModel.entries,
                displayConfig: mapModel.displayConfig,
                flashlight: mapModel.flashlight
            ),
            pins: pins,
            pointer: mapModel.pointer,
            healthPercents: pins.map { healthPercent(for: $0) },
            activeAttackerPinId: battleRound.isRunning ? battleRound.activePinId : nil
        )
    }

    /// Draws the table again for as long as the task runs, whenever the game's current map
    /// changes: the board when its rooms, doors, photo or size changed, the pawns when only the
    /// pins did. The first state is the one the table was set up with.
    func followGameMap() async {
        var drawn: ExternalDisplayState?
        let changes = Observations { [weak self] in self?.externalDisplayState() }
        for await state in changes {
            guard !Task.isCancelled else { return }
            guard let state else { continue }
            defer { drawn = state }
            guard let previous = drawn else { continue }
            if previous.mapId != state.mapId || previous.board != state.board {
                await handleMapChange(isGameMaster: isGameMaster)
            } else if previous != state {
                syncPawnsWithMapPins()
            }
        }
    }
}

#endif
