// @copyright André Trettin

#if os(iOS) || os(macOS)
import CoreGraphics
import CoreRPG
import Foundation
import MapRPG
import RealityKit
import os.log

@MainActor
final class PortableGameSetup {
    let root: Entity
    let board: Board
    let pinContainer: Entity
    /// Container for invisible room fog hit-test volumes, parallel to `pinContainer`.
    let roomHitContainer: Entity
    var pinPawns: [PinPawn] = []
    var roomHitAreas: [RoomHitArea] = []
    /// The touch volumes of the doors and lights.
    let fixtureContainer: Entity
    var fixtureAreas: [TableFixtureArea] = []
    /// The relief of the landscape map the pins were last placed on, as this viewer sees it.
    var ground: TableTerrain?

    init(root: Entity) {
        self.root = root
        PinComponent.registerComponent()
        RoomComponent.registerComponent()
        DoorComponent.registerComponent()
        LightSwitchComponent.registerComponent()
        BoardSurfaceComponent.registerComponent()

        board = Board()
        root.addChild(board.entity)

        pinContainer = Entity()
        pinContainer.name = "PinContainer"
        root.addChild(pinContainer)

        roomHitContainer = Entity()
        roomHitContainer.name = "RoomHitContainer"
        root.addChild(roomHitContainer)

        fixtureContainer = Entity()
        fixtureContainer.name = "FixtureContainer"
        root.addChild(fixtureContainer)
    }
}
#endif
