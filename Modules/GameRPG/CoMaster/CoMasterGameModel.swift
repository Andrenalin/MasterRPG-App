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
    /// The party stands in no staircase.
    case noStairs
    case battleNotStarted
}

/// A running Co-Master game on the host's device: the story, where the party is in it, and the room it stands in. The live
/// facts (creatures alive, a battle running) are read from the maps when needed, so they never go stale here.
@MainActor @Observable
final class CoMasterGameModel {
    let story: CoMasterStory
    let adventureId: UUID
    /// Stage and whether the map of the place is entered. The battle flag is read from the live game, not kept here.
    var progress = CoMasterSituation()
    /// The Map and the room the party stands in.
    var partyMapId: UUID?
    var partyRoomId: UUID?
    var notice: CoMasterNotice?
    /// An action is running: the panel offers no second one.
    var isWorking = false

    init(story: CoMasterStory, adventureId: UUID) {
        self.story = story
        self.adventureId = adventureId
    }

    var placeIndex: Int? {
        if case .place(let index) = progress.stage, story.places.indices.contains(index) { index } else { nil }
    }

    var place: CoMasterStory.Place? {
        placeIndex.map { story.places[$0] }
    }
}
