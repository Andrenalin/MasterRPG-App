// @copyright André Trettin

import AdventureRPG
import Foundation
import Observation

/// Something the co-master tried that the story does not allow right now; the panel tells why.
enum CoMasterNotice: Equatable, Sendable {
    /// A shown room next to the door still holds living creatures.
    case lockedByFoes(roomName: String)
    case battleRunning
    /// The door is not in the room the party stands in.
    case doorNotNextToParty
    /// The door leads nowhere: no other room touches it.
    case nothingBehind
    /// The party stands in no staircase, or the staircase leads to no floor of this step.
    case noStairs
    case battleNotStarted
}

/// A running Co-Master game on the host's device: the decision tree, the step the party is in, and the room it stands in. The live
/// facts (creatures alive, a battle running) are read from the maps when needed, so they never go stale here.
@MainActor @Observable
final class CoMasterGameModel {
    let tree: CoMasterTree
    let adventureId: UUID
    /// The step the party is in.
    private(set) var nodeId: UUID
    /// The Map of the step is shared and the party stands on it. The battle flag is read from the live game, not kept here.
    var mapIsEntered = false
    /// The story ended: the co-master chose "Finish" at an ending.
    var isFinished = false
    /// The Map and the room the party stands in.
    var partyMapId: UUID?
    var partyRoomId: UUID?
    var notice: CoMasterNotice?
    /// An action is running: the panel offers no second one.
    var isWorking = false

    /// The language of the story: the words around it (buttons, notes) are shown in it.
    let locale: Locale

    init(tree: CoMasterTree, adventureId: UUID, locale: Locale? = nil) {
        self.tree = tree
        self.adventureId = adventureId
        self.locale = locale ?? CoMasterStoryLanguage.locale(of: tree)
        nodeId = tree.startId
    }

    var node: CoMasterTree.Node { tree.node(nodeId) ?? tree.start }

    /// The party goes on to another step: nothing of the last one stays entered.
    func moveTo(_ id: UUID) {
        guard tree.node(id) != nil else { return }
        nodeId = id
        mapIsEntered = false
        partyMapId = nil
        partyRoomId = nil
    }
}
