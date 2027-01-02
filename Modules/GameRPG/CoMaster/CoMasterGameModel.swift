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
    /// The Map of the step is gone or has no room.
    case mapMissing
    /// A roll is open: the party goes nowhere before it is made.
    case rollFirst
}

/// What the party found or heard in a room: shown in the Story View under the room's text.
struct CoMasterDiscovery: Equatable, Sendable, Identifiable {
    var id = UUID()
    /// What the party did ("Listening at the door to 3. Stable"); `nil` for a search, whose text speaks for itself.
    var heading: String?
    var text: String
    /// The Tables the text links to, such as what lies in a chest.
    var tables: [CoMasterTree.TableLink] = []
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
    /// The Map of the step could not be entered: the story offers its choices without it.
    var isMapMissing = false
    /// The story ended: the co-master chose "Finish" at an ending.
    var isFinished = false
    /// The table player made for the host's own Character: of this game only, never saved to the Adventure.
    var hostTablePlayerId: UUID?
    /// The Map and the room the party stands in.
    var partyMapId: UUID?
    var partyRoomId: UUID?
    var notice: CoMasterNotice?
    /// An action is running: the panel offers no second one.
    var isWorking = false

    /// What the party did in its rooms (searched, listened, took the risk): each is done once.
    private var doneActions: Set<DoneAction> = []
    /// What the party found, by room.
    private(set) var discoveries: [UUID: [CoMasterDiscovery]] = [:]
    /// The steps the party has been to: a question is offered once.
    private(set) var visitedIds: Set<UUID> = []
    /// The checks the party has rolled, by step: each is rolled once.
    private var rolledChecks: [UUID: Set<String>] = [:]

    /// The titles of the checks rolled at the step the party is at.
    var rolledChecksOfNode: Set<String> { rolledChecks[nodeId] ?? [] }

    /// The party rolled the check `title` of the step it is at.
    func recordRolledCheck(_ title: String) {
        rolledChecks[nodeId, default: []].insert(title)
    }
    /// The rooms whose risk the party is taking or has taken.
    private(set) var attemptedRiskRoomIds: Set<UUID> = []
    /// The rooms whose sleeping creatures the party got past, and those where it woke them.
    private(set) var sneakedRoomIds: Set<UUID> = []
    private(set) var wokenRoomIds: Set<UUID> = []

    func attemptRisk(in roomId: UUID) {
        attemptedRiskRoomIds.insert(roomId)
    }

    /// The roll to get past the sleepers of the room was made.
    func recordSneak(in roomId: UUID, isSuccess: Bool, discovery: CoMasterDiscovery) {
        if isSuccess {
            sneakedRoomIds.insert(roomId)
        } else {
            wokenRoomIds.insert(roomId)
        }
        discoveries[roomId, default: []].append(discovery)
    }

    /// The room the party was last in on each Map, by Map: travelling on a hex map shows the way from there.
    var lastRoomIds: [UUID: UUID] = [:]

    private struct DoneAction: Hashable {
        var roomId: UUID
        var action: CoMasterRoomAction
    }

    func isDone(_ action: CoMasterRoomAction, in roomId: UUID) -> Bool {
        doneActions.contains(DoneAction(roomId: roomId, action: action))
    }

    /// The party did `action` in the room and found `discovery`.
    func record(_ action: CoMasterRoomAction, in roomId: UUID, discovery: CoMasterDiscovery) {
        doneActions.insert(DoneAction(roomId: roomId, action: action))
        discoveries[roomId, default: []].append(discovery)
    }

    /// The language of the story: the words around it (buttons, notes) are shown in it.
    let locale: Locale

    init(tree: CoMasterTree, adventureId: UUID, locale: Locale? = nil) {
        self.tree = tree
        self.adventureId = adventureId
        self.locale = locale ?? CoMasterStoryLanguage.locale(of: tree)
        nodeId = tree.startId
        visitedIds = [tree.startId]
    }

    var node: CoMasterTree.Node { tree.node(nodeId) ?? tree.start }

    /// The party goes on to another step. The new step is not entered yet, but the Map and the room the party stands in are
    /// kept: a step on the same Map goes on from there.
    func moveTo(_ id: UUID) {
        guard tree.node(id) != nil else { return }
        nodeId = id
        visitedIds.insert(id)
        mapIsEntered = false
        isMapMissing = false
    }
}
